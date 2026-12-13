// SPDX-License-Identifier: Apache-2.0
package std.llm_image_linux

import std.bytes as raw
import std.llm_media as media

extern function _info(path as cstr, width as bytes, height as bytes) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_file_info" returns ptr
extern function _load(path as cstr, width as i32, height as i32, preserve as i32, detail as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_new_from_file_at_scale" returns ptr
extern function _width(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_width" returns i32
extern function _height(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_height" returns i32
extern function _stride(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_rowstride" returns i32
extern function _channels(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_n_channels" returns i32
extern function _bits(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_bits_per_sample" returns i32
extern function _pixels(image as ptr) from "libgdk_pixbuf-2.0.so.0" symbol "gdk_pixbuf_get_pixels" returns ptr
extern function _release(image as ptr) from "libgobject-2.0.so.0" symbol "g_object_unref" returns void
extern function _copy(destination as bytes, source as ptr, count as u64) from "libc.so.6" symbol "memmove" returns ptr

function _decode(image, width, height)
  channels = _channels(image)
  stride = _stride(image)
  if _bits(image) != 8 or (channels != 3 and channels != 4) or stride < width * channels or _width(image) != width or _height(image) != height then
    return error(1796, "unsupported Linux image pixel layout")
  end if
  pixels = _pixels(image)
  if pixels == 0 then return error(1796, "could not read Linux image pixels") end if
  row = bytes(width * channels)
  result = bytes(width * height * 4)
  for y = 0 to height - 1
    _copy(row, pixels + y * stride, len(row))
    for x = 0 to width - 1
      source = x * channels
      destination = (y * width + x) * 4
      result[destination] = row[source + 2]
      result[destination + 1] = row[source + 1]
      result[destination + 2] = row[source]
      alpha = 255
      if channels == 4 then alpha = row[source + 3] end if
      result[destination + 3] = alpha
    end for
  end for
  return media.Image(width, height, result)
end function

function load(path, maximum, multiple)
  width = bytes(4)
  height = bytes(4)
  format = _info(path, width, height)
  if format == 0 then return error(1796, "could not identify the image file") end if
  size = media.imageSize(raw.readU32LE(width, 0), raw.readU32LE(height, 0), maximum, multiple)
  image = _load(path, size[0], size[1], 0, 0)
  if image == 0 then return error(1796, "Linux could not decode the image") end if
  result = try(_decode(image, size[0], size[1]))
  _release(image)
  return result
end function
