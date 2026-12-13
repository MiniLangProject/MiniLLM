// SPDX-License-Identifier: Apache-2.0
package std.llm_image_windows

import std.bytes as raw
import std.math as math

extern function _start(token as bytes, options as bytes, output as ptr) from "gdiplus.dll" symbol "GdiplusStartup" returns i32
extern function _stop(token as ptr) from "gdiplus.dll" symbol "GdiplusShutdown" returns void
extern function _load(path as wstr, image as bytes) from "gdiplus.dll" symbol "GdipLoadImageFromFile" returns i32
extern function _width(image as ptr, width as bytes) from "gdiplus.dll" symbol "GdipGetImageWidth" returns i32
extern function _height(image as ptr, height as bytes) from "gdiplus.dll" symbol "GdipGetImageHeight" returns i32
extern function _create(width as i32, height as i32, stride as i32, format as i32, scan as ptr, bitmap as bytes) from "gdiplus.dll" symbol "GdipCreateBitmapFromScan0" returns i32
extern function _graphics(image as ptr, graphics as bytes) from "gdiplus.dll" symbol "GdipGetImageGraphicsContext" returns i32
extern function _interpolation(graphics as ptr, mode as i32) from "gdiplus.dll" symbol "GdipSetInterpolationMode" returns i32
extern function _draw(graphics as ptr, image as ptr, x as i32, y as i32, w as i32, h as i32) from "gdiplus.dll" symbol "GdipDrawImageRectI" returns i32
extern function _deleteGraphics(graphics as ptr) from "gdiplus.dll" symbol "GdipDeleteGraphics" returns i32
extern function _lock(image as ptr, rect as bytes, flags as u32, format as i32, data as bytes) from "gdiplus.dll" symbol "GdipBitmapLockBits" returns i32
extern function _unlock(image as ptr, data as bytes) from "gdiplus.dll" symbol "GdipBitmapUnlockBits" returns i32
extern function _dispose(image as ptr) from "gdiplus.dll" symbol "GdipDisposeImage" returns i32
extern function _copy(destination as ptr, source as ptr, count as u64) from "kernel32.dll" symbol "RtlMoveMemory" returns ptr

const IMAGE_ERROR = 1796
const ARGB32 = 0x26200A

function _ptr(data, offset)
  return raw.readU32LE(data, offset) | (raw.readU32LE(data, offset + 4) << 32)
end function

struct Image
  width
  height
  bgra
end struct

function _pixels(bitmap, w, h)
  bounds = bytes(16)
  raw.writeU32LE(bounds, 8, w)
  raw.writeU32LE(bounds, 12, h)
  data = bytes(32)
  if _lock(bitmap, bounds, 1, ARGB32, data) != 0 then return error(IMAGE_ERROR, "could not read image pixels") end if
  stride = raw.readU32LE(data, 8)
  if stride >= 0x80000000 then stride = stride - 0x100000000 end if
  scan = _ptr(data, 16)
  if scan == 0 or math.abs(stride) < w * 4 then
    status = _unlock(bitmap, data)
    return error(IMAGE_ERROR, "invalid image stride")
  end if
  pixels = bytes(w * h * 4)
  for y = 0 to h - 1
    _copy(nativeBytesPtr(pixels) + y * w * 4, scan + y * stride, w * 4)
  end for
  status = _unlock(bitmap, data)
  return Image(w, h, pixels)
end function

function _resize(image, maximum, multiple)
  slot = bytes(8)
  if _width(image, slot) != 0 then return error(IMAGE_ERROR, "could not read image width") end if
  width = raw.readU32LE(slot, 0)
  if _height(image, slot) != 0 then return error(IMAGE_ERROR, "could not read image height") end if
  height = raw.readU32LE(slot, 0)
  if width < 1 or height < 1 or width > 20000 or height > 20000 or width * height > 100000000 then
    return error(IMAGE_ERROR, "unsupported image dimensions")
  end if
  larger = math.max(width, height)
  scale = 1.0
  if larger > maximum then scale = maximum / larger end if
  w = math.max(multiple, math.roundInt(width * scale / multiple) * multiple)
  h = math.max(multiple, math.roundInt(height * scale / multiple) * multiple)
  if _create(w, h, 0, ARGB32, 0, slot) != 0 then return error(IMAGE_ERROR, "could not create resized image") end if
  bitmap = _ptr(slot, 0)
  if _graphics(bitmap, slot) != 0 then
    status = _dispose(bitmap)
    return error(IMAGE_ERROR, "could not initialize image resampling")
  end if
  graphics = _ptr(slot, 0)
  status = _interpolation(graphics, 7) // high quality bicubic
  drawn = _draw(graphics, image, 0, 0, w, h)
  status = _deleteGraphics(graphics)
  result = try(_pixels(bitmap, w, h))
  status = _dispose(bitmap)
  if drawn != 0 then return error(IMAGE_ERROR, "could not resize image") end if
  return result
end function

function load(path, maximum, multiple)
  options = bytes(24)
  raw.writeU32LE(options, 0, 1)
  slot = bytes(8)
  if _start(slot, options, 0) != 0 then return error(IMAGE_ERROR, "could not initialize Windows image decoder") end if
  token = _ptr(slot, 0)
  if _load(path, slot) != 0 then
    _stop(token)
    return error(IMAGE_ERROR, "could not decode the image")
  end if
  image = _ptr(slot, 0)
  result = try(_resize(image, maximum, multiple))
  status = _dispose(image)
  _stop(token)
  return result
end function
