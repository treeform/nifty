## A fragmented process pipe must preserve bytes across short reads.
import std/[os, osproc, streams, strutils]
import processstreams

const
  Expected = "fragmented\0output\r\nlast byte\n"
  ChildExpected = "fragmented\0output\rlast byte"

if paramCount() == 1 and paramStr(1) == "--fragments":
  for value in ChildExpected:
    stdout.write(value)
    stdout.flushFile()
    sleep(1)
  quit(0)

type FragmentedStream = ref object of StreamObj
  data: string
  position: int

proc readFragment(stream: Stream, buffer: pointer, length: int): int =
  ## Simulates a pipe that delivers a complete output in short fragments.
  let fragmented = FragmentedStream(stream)
  result = min(2, min(length, fragmented.data.len - fragmented.position))
  if result > 0:
    copyMem(buffer, addr fragmented.data[fragmented.position], result)
    fragmented.position += result

let stream = FragmentedStream(data: Expected, readDataImpl: readFragment)
doAssert stream.readToEnd() == Expected

let large = ChildExpected.repeat(16384)
if paramCount() == 1 and paramStr(1) == "--large":
  stdout.write(large)
  quit(0)

for (mode, expected) in [("--fragments", ChildExpected), ("--large", large)]:
  let process = startProcess(getAppFilename(), args = @[mode],
    options = {poStdErrToStdOut})
  let (output, status) = process.captureOutput(10_000)
  process.close()
  doAssert status == 0
  doAssert output == expected
echo "Fragmented process output preserved through EOF"
