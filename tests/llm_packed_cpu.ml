// SPDX-License-Identifier: Apache-2.0
import std.time as clock
import std.array as arrays
import std.llm_gguf as gguf
import std.llm_tensor as tensor
import std.llm_packed_cpu as cpu
import std.llm_qwen35_cpu as qwen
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

function matrix(width,rows)
  values = array(width*rows)
  for i = 0 to len(values)-1
    values[i] = ((i*11 + i div width*3) % 29 - 14)*0.004
  end for
  return tensor.Matrix(width,rows,gguf.TYPE_F32,width*4,tensor.packFloat32(values),void)
end function

// Compare the entire mixed decoder, including partial RoPE, grouped heads,
// more tokens than the convolution history and a non-multiple-of-eight tail.
function verifyState(pool,kvHeads)
  norm = array(64,1.0)
  head = array(32,0.93)
  vocab = matrix(64,16)
  dense = qwen.DenseAttention(true,matrix(64,128),matrix(64,32*kvHeads),matrix(64,32*kvHeads),head,head,matrix(64,64))
  taps = array(512)
  for i = 0 to len(taps)-1
    taps[i] = ((i*7)%17 - 8)*0.13
  end for
  delta = qwen.DeltaAttention(4,1,2,32,matrix(64,128),matrix(64,64),matrix(64,2),matrix(64,2),[0.2,0.3],[-0.5,-0.6],taps,head,matrix(64,64),void,void,true)
  layers = []
  // Stack two dense layers so a future-token leak during prefill affects the
  // final logits as well as the intermediate representation.
  for each attention in [delta,dense,dense]
    layers = layers + [qwen.Layer(len(layers)==0,norm,attention,norm,matrix(64,128),matrix(64,128),matrix(128,64),void,void,void,void,void,void,void,void)]
  end for
  model = qwen.QwenModel(false,true,void,"",64,32,2,kvHeads,64,0.00001,[1.0,0.7,0.2,0.1,0.03,0.02,0.01,0.005],[],layers,vocab,norm,vocab,false,0,0,0)
  if not cpu.accepts(model) then return error(1,"expected supported model") end if
  scalar = model.newSession(64)
  packed = cpu.create(model,64)
  packed.pool = pool
  tokens = [0,5,6,3,7,9,1,2,4,8]
  for each id in tokens
    scalar.forward(id,false)
  end for
  expected = scalar.forward(11,true)
  packed.prefill(tokens,0,7,0)
  checkpoint = packed.checkpoint()
  for i = 0 to 1
    if i == 1 then packed.rewind(7,checkpoint) end if
    packed.prefill(tokens,7,3,0)
    compare(packed.forward(11,true),expected,0.00005)
  end for
  packed.reset()
  for each id in tokens
    packed.forward(id,false)
  end for
  compare(packed.forward(11,true),expected,0.00005)
  scalar.reset()
  packed.reset()
  tokens = tokens + tokens + tokens + tokens
  for each id in tokens
    scalar.forward(id,false)
  end for
  packed.prefill(tokens,0,len(tokens),0)
  if len(packed.scores) < 2 then return error(1,"expected parallel attention") end if
  compare(packed.forward(11,true),scalar.forward(11,true),0.00005)
  packed.close()
  scalar.close()
  print "Packed CPU scalar comparison, reset and rewind OK"
end function

function main(args)
  if cpu.ready() != 1 then return error(1,"CPU needs AVX2, FMA and F16C") end if
  pool = workers.ThreadPool.new(8)
  verifyState(pool,1)
  verifyState(pool,2)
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
