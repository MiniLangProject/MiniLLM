// SPDX-License-Identifier: Apache-2.0
// Read the initializers and named weight bindings of the Nemotron ONNX export.
// The FastConformer and transducer execute in the native decoder.
package std.llm_nemotron_onnx

import std.bytes as raw
import std.ds.hashmap as map
import std.ds.list as lists
import std.io.file as files
import std.llm_gguf as gguf

const ERR = 1797
const FLOAT = 1
const UINT8 = 2
const INT8 = 3

struct Cursor
  data
  at
  stop

  function number()
    value = 0
    for shift = 0 to 8
      if this.at >= this.stop then return error(ERR, "Truncated Nemotron protobuf") end if
      b = this.data[this.at]
      this.at = this.at + 1
      if shift == 8 and (b & 0xFC) != 0 then return error(ERR, "Nemotron protobuf integer exceeds bounds") end if
      value = value | ((b & 127) << (shift * 7))
      if b < 128 then return value end if
    end for
    return error(ERR, "Invalid Nemotron protobuf integer")
  end function

  function take(count)
    if count < 0 or count > this.stop - this.at then return error(ERR, "Truncated Nemotron field") end if
    start = this.at
    this.at = start + count
    return start
  end function

  function nested()
    length = this.number()
    start = this.take(length)
    return Cursor(this.data, start, start + length)
  end function

  function text()
    field = this.nested()
    if field.stop - field.at > 65536 then return error(ERR, "Nemotron metadata string is too long") end if
    return raw.decodeUtf8OrError(slice(this.data, field.at, field.stop - field.at))
  end function

  function skip(wire)
    if wire == 0 then
      // Unknown fields can contain negative int64 values.
      for i = 0 to 9
        at = this.take(1)
        if this.data[at] < 128 then return true end if
      end for
      return error(ERR, "Invalid Nemotron protobuf integer")
    end if
    if wire == 1 then return this.take(8) end if
    if wire == 2 then return this.take(this.number()) end if
    if wire == 5 then return this.take(4) end if
    return error(ERR, "Unknown Nemotron protobuf encoding")
  end function
end struct

struct Initializer
  name
  kind
  shape
  start
  size
  scalar
end struct

struct Model
  data
  weights
  bindings
  metadata

  function tensor(name)
    value = this.weights.get(name)
    if value is void then return error(ERR, "Missing Nemotron tensor " + name) end if
    return value
  end function

  function scalar(name)
    t = this.tensor(name)
    if t.size == 0 and t.scalar is not void then return t.scalar end if
    if t.kind == FLOAT and t.size == 4 then return gguf.float32(raw.readU32LE(this.data, t.start)) end if
    if (t.kind == UINT8 or t.kind == INT8) and t.size == 1 then
      v = this.data[t.start]
      if t.kind == INT8 and v >= 128 then return v - 256 end if
      return v
    end if
    return error(ERR, "Invalid Nemotron scalar " + name)
  end function

  function binding(name)
    value = this.bindings.get(name)
    if value is void then return error(ERR, "Missing Nemotron weight binding " + name) end if
    return value
  end function
end struct

function _initializer(field)
  result = Initializer("", 0, [], 0, 0, void)
  while field.at < field.stop
    tag = field.number()
    id = tag >> 3
    wire = tag & 7
    if id == 1 and wire == 0 then result.shape = result.shape + [field.number()]
    else if id == 1 and wire == 2 then
      shape = field.nested()
      while shape.at < shape.stop
        result.shape = result.shape + [shape.number()]
      end while
    else if id == 2 and wire == 0 then result.kind = field.number()
    else if id == 4 and wire == 5 then result.scalar = gguf.float32(raw.readU32LE(field.data, field.take(4)))
    else if id == 4 and wire == 2 then
      packed = field.nested()
      result.start = packed.at
      result.size = packed.stop - packed.at
    else if id == 5 and wire == 0 then result.scalar = field.number()
    else if id == 5 and wire == 2 then
      packed = field.nested()
      if packed.at < packed.stop and packed.stop - packed.at < 9 then
        value = packed.number()
        if packed.at == packed.stop then result.scalar = value end if
      end if
    else if id == 8 and wire == 2 then result.name = field.text()
    else if id == 9 and wire == 2 then
      values = field.nested()
      result.start = values.at
      result.size = values.stop - values.at
    else skipped = field.skip(wire) end if
  end while
  if result.name == "" or len(result.shape) > 8 then return error(ERR, "Invalid Nemotron initializer") end if
  return result
end function

function _node(model, field)
  inputs = lists.List.new()
  name = ""
  op = ""
  while field.at < field.stop
    tag = field.number()
    if tag == 10 then inputs.add(field.text())
    else if tag == 26 then name = field.text()
    else if tag == 34 then op = field.text()
    else skipped = field.skip(tag & 7) end if
  end while
  if op == "MatMulInteger" or op == "ConvInteger" or op == "DynamicQuantizeLSTM" then
    if inputs.len() < 4 or name == "" or model.bindings.has(name) then return error(ERR, "Invalid Nemotron weight binding") end if
    model.bindings.set(name, inputs.toArray())
  end if
end function

function _graph(model, field)
  while field.at < field.stop
    tag = field.number()
    if tag == 10 then
      bound = _node(model, field.nested())
    else if tag == 42 then
      init = _initializer(field.nested())
      if model.weights.has(init.name) then return error(ERR, "Duplicate Nemotron initializer " + init.name) end if
      model.weights.set(init.name, init)
    else skipped = field.skip(tag & 7) end if
  end while
end function

function _metadata(model, field)
  key = ""
  value = ""
  while field.at < field.stop
    tag = field.number()
    if tag == 10 then key = field.text()
    else if tag == 18 then value = field.text()
    else skipped = field.skip(tag & 7) end if
  end while
  if key != "" then model.metadata.set(key, value) end if
end function

function open(path)
  file = files.openRead(path)
  defer file.close()
  size = file.size()
  if size < 1 or size > 805306368 then return error(ERR, "Invalid Nemotron ONNX file size") end if
  data = bytes(size)
  read = file.readExactAt(0, data, 0, size)
  model = Model(data, map.HashMap.new(), map.HashMap.new(), map.HashMap.new())
  cursor = Cursor(data, 0, size)
  graph = false
  while cursor.at < cursor.stop
    tag = cursor.number()
    if tag == 58 then
      if graph then return error(ERR, "Nemotron ONNX contains more than one graph") end if
      loaded = _graph(model, cursor.nested())
      graph = true
    else if tag == 114 then
      loaded = _metadata(model, cursor.nested())
    else skipped = cursor.skip(tag & 7) end if
  end while
  if not graph or model.weights.count() == 0 then return error(ERR, "Nemotron ONNX has no weights") end if
  return model
end function
