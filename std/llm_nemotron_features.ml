// SPDX-License-Identifier: Apache-2.0
package std.llm_nemotron_features

import std.ds.list as lists
import std.math as math

const FFT = 512
const WINDOW = 400
const HOP = 160
const MEL = 128

struct Frontend
  reversal
  cosine
  sine
  window
  filters

  static function create()
    reversal = array(FFT)
    cosine = array(FFT div 2)
    sine = array(FFT div 2)
    window = array(WINDOW)
    for i = 0 to FFT - 1
      bits = 0
      for j = 0 to 8
        bits = (bits << 1) | ((i >> j) & 1)
      end for
      reversal[i] = bits
      if i < FFT div 2 then
        angle = -6.283185307179586 * i / FFT
        cosine[i] = math.cos(angle)
        sine[i] = math.sin(angle)
      end if
      if i < WINDOW then window[i] = 0.5 - 0.5 * math.cos(6.283185307179586 * i / (WINDOW - 1)) end if
    end for
    step = math.ln(6.4) / 27.0
    maximum = 15.0 + math.ln(8.0) / step
    edges = array(MEL + 2)
    for i = 0 to MEL + 1
      mel = maximum * i / (MEL + 1)
      if mel < 15.0 then edges[i] = mel / 0.015
      else edges[i] = 1000.0 * math.exp((mel - 15.0) * step) end if
    end for
    filters = array(MEL)
    spacing = 16000.0 / FFT
    for i = 0 to MEL - 1
      lower = edges[i]
      center = edges[i + 1]
      upper = edges[i + 2]
      first = math.ceilInt(lower / spacing)
      last = math.min(FFT div 2, math.floorInt(upper / spacing))
      weights = array(math.max(0, last - first + 1))
      for j = 0 to len(weights) - 1
        hz = (first + j) * spacing
        weights[j] = math.min((hz - lower) / (center - lower), (upper - hz) / (upper - center)) * 2.0 / (upper - lower)
      end for
      filters[i] = [first, weights]
    end for
    return Frontend(reversal, cosine, sine, window, filters)
  end function

  function frame(samples, origin)
    real = array(FFT, 0.0)
    imaginary = array(FFT, 0.0)
    previous = _sample(samples, origin)
    for i = 0 to WINDOW - 1
      sample = _sample(samples, origin + i)
      real[this.reversal[i]] = (sample - 0.97 * previous) * this.window[i]
      previous = sample
    end for
    size = 2
    while size <= FFT
      half = size div 2
      stride = FFT div size
      start = 0
      while start < FFT
        for j = 0 to half - 1
          k = start + j
          l = k + half
          index = j * stride
          r = real[l] * this.cosine[index] - imaginary[l] * this.sine[index]
          x = real[l] * this.sine[index] + imaginary[l] * this.cosine[index]
          real[l] = real[k] - r
          imaginary[l] = imaginary[k] - x
          real[k] = real[k] + r
          imaginary[k] = imaginary[k] + x
        end for
        start = start + size
      end while
      size = size * 2
    end while
    for i = 0 to FFT div 2
      real[i] = real[i] * real[i] + imaginary[i] * imaginary[i]
    end for
    features = array(MEL)
    for i = 0 to MEL - 1
      filter = this.filters[i]
      sum = 0.0
      for j = 0 to len(filter[1]) - 1
        sum = sum + real[filter[0] + j] * filter[1][j]
      end for
      features[i] = math.ln(sum + 0.000000059604644775390625)
    end for
    return features
  end function
end struct

function _sample(samples, i)
  if i < 0 then i = -i - 1 end if
  if i >= len(samples) then return 0.0 end if
  return samples[i]
end function

struct Stream
  frontend
  samples
  origin

  static function create(frontend)
    return Stream(frontend, [], -120)
  end function

  function accept(input)
    all = this.samples + input
    origin = this.origin
    result = lists.List.new()
    while origin + WINDOW <= len(all)
      result.add(this.frontend.frame(all, origin))
      origin = origin + HOP
    end while
    first = math.max(0, origin)
    retained = array(len(all) - first)
    for i = 0 to len(retained) - 1
      retained[i] = all[first + i]
    end for
    this.samples = retained
    this.origin = origin - first
    return result.toArray()
  end function
end struct
