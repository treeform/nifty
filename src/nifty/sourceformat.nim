## Physical source files use UTF-8 without a BOM and LF line endings.

proc sourceFormatProblem*(source: string): tuple[offset: int, message: string] =
  ## Returns the first invalid byte, or -1 for valid source. Check complete
  ## Unicode scalar encodings, including overlong forms and surrogate values.
  if source.len >= 3 and source[0 .. 2] == "\xEF\xBB\xBF":
    return (0, "source must be UTF-8 without a BOM")
  var i = 0
  while i < source.len:
    let first = ord(source[i])
    if first == 13:
      return (i, "source must use LF line endings; replace CRLF or CR with LF")
    if first == 0:
      return (i, "source must not contain NUL bytes; save it as UTF-8")
    if first < 128:
      inc i
      continue
    let width =
      if first in 0xC2 .. 0xDF: 2
      elif first in 0xE0 .. 0xEF: 3
      elif first in 0xF0 .. 0xF4: 4
      else: 0
    if width == 0 or source.len - i < width:
      return (i, "source is not valid UTF-8")
    for j in 1 ..< width:
      if ord(source[i + j]) notin 0x80 .. 0xBF:
        return (i, "source is not valid UTF-8")
    let second = ord(source[i + 1])
    if (first == 0xE0 and second < 0xA0) or
        (first == 0xED and second >= 0xA0) or
        (first == 0xF0 and second < 0x90) or
        (first == 0xF4 and second > 0x8F):
      return (i, "source is not valid UTF-8")
    i += width
  (-1, "")
