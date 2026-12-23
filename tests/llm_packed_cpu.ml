// SPDX-License-Identifier: Apache-2.0
import std.time as clock
import std.array as arrays
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_packed_cpu as cpu
import std.concurrent.thread_pool as workers
import std.math as math

function compare(actual, expected, tolerance)
  if len(actual) != len(expected) then return error(1, "wrong shape") end if
  for i = 0 to len(actual)-1
    if not (math.abs(actual[i]-expected[i]) <= tolerance * (1.0+math.abs(expected[i]))) then
      return error(1,"mismatch at "+str(i)+" actual "+str(actual[i])+" expected "+str(expected[i]))
    end if
  end for
end function

function main(args)
  if cpu.ready() != 1 then return error(1,"CPU needs AVX2, FMA and F16C") end if
  pool = workers.ThreadPool.new(8)
  file = gguf.open(args[0])
  for each name in ["blk.0.ffn_gate.weight","blk.3.attn_output.weight","blk.0.attn_qkv.weight","blk.0.ssm_out.weight","blk.0.ssm_alpha.weight"]
    dims = file.tensor(name).dimensions
    m = tensor.load(file,name,dims[0],dims[1])
    print name + " " + str(m.kind)
    if not cpu.supported(m) then return error(1,"unsupported test matrix") end if
    for each row in [0,m.rows-1]
      compare(tensor.unpackFloat32(cpu.embed(m,row)),m.row(row),0.0000001)
    end for
    x = array(m.width)
    for i = 0 to m.width-1
      x[i] = ((i*11) % 17 - 8) * 0.125
    end for
    packed = tensor.packFloat32(x)
    expected = m.multiplyRows(x,void,0,16)
    values = tensor.unpackFloat32(cpu.project(m,packed,pool))
    compare(arrays.slice(values,0,16),expected,0.00002)
    batch = packed + tensor.packFloat32(array(m.width,0.0)) + packed
    values = tensor.unpackFloat32(cpu.project(m,batch,pool))
    compare(arrays.slice(values,0,16),expected,0.00002)
    compare(arrays.slice(values,m.rows,16),array(16,0.0),0.0)
    compare(arrays.slice(values,m.rows*2,16),expected,0.00002)
    if name == "blk.0.ffn_gate.weight" then
      for each count in [1,16]
        data = bytes(0)
        for t = 0 to count-1
          data = data + packed
        end for
        started = clock.ticks()
        for i = 0 to 39
          result = cpu.project(m,data,pool)
        end for
        print "40 full 6144-row projections batch "+str(count)+" in "+str(clock.ticks()-started)+" ms"
      end for
    end if
  end for
  file.close()
  pool.close()
  print "Packed CPU projections OK"
  return 0
end function
