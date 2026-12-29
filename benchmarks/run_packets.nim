## Lock-aware, fixed-work experiment. Build normally, then run without an outer lock.
import std/[os, monotimes, times, json, strutils]
import benchmark_lock
import ../tests/packetfixtures
import nifty/backend/[engine, irinlines, iroptimizations, memories, context]

const
  Samples = 21
  Names = ["scalar", "packet/scalar-tail", "packet/masked-tail"]

proc worker(mode, outputDir: string, elementCount: int) =
  let repetitions = if elementCount <= 4: 50000 else: 1
  var module = packetFixture()
  let entries = module.addMaps()
  if mode == "inline":
    for i in 0 ..< 3:
      discard module.inlineIr()
      module.optimizeIr()
  let image = emitNative(module,
    when defined(arm64): Arm64Target else: Amd64Target)
  writeFile(outputDir / (mode & ".ir"), module.dumpModule())
  var bytes = newString(image.bytes.len)
  copyMem(bytes[0].addr, unsafeAddr image.bytes[0], image.bytes.len)
  writeFile(outputDir / (mode & ".bin"), bytes)
  var code = initCodeBuffer(image.bytes)
  defer: code.release()
  type Entry = proc(context, input, output, count: pointer) {.cdecl, raises: [].}
  var functions: array[3, Entry]
  for k, index in entries:
    functions[k] = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[index]))
  var
    ctx: RuntimeContext
    count = uint64(elementCount)
    input = newSeq[float32](elementCount)
    reference = newSeq[uint32](elementCount)
    output = newSeq[uint32](elementCount)
    measured: array[3, seq[float64]]
  for i in 0 ..< elementCount: input[i] = float32(i mod 1001 - 500) / 32
  functions[0](ctx.addr, input[0].addr, reference[0].addr, count.addr)
  for f in functions:
    f(ctx.addr, input[0].addr, output[0].addr, count.addr)
    doAssert output == reference
  # Rotate order to reduce systematic frequency/cache bias. Check results
  # outside each measured region; compilation and locking are also excluded.
  for sample in 0 ..< Samples:
    for position in 0 ..< 3:
      let index = (sample + position) mod 3
      let began = getMonoTime()
      for repetition in 0 ..< repetitions:
        functions[index](ctx.addr, input[0].addr, output[0].addr, count.addr)
      measured[index].add(float64((getMonoTime() - began).inNanoseconds) /
        (1e6 * float64(repetitions)))
      doAssert output == reference
  var report = %*{"mode": mode, "count": elementCount, "samples": Samples,
    "repetitions": repetitions,
    "machine_code_bytes": image.bytes.len, "entries": entries,
    "offsets": image.offsets, "results": newJArray()}
  for i, name in Names:
    let stats = summarize(measured[i])
    report["results"].add(%*{"name": name, "min_ms": stats.min,
      "median_ms": stats.median, "max_ms": stats.max,
      "samples_ms": stats.samples})
    echo mode, " n=", elementCount, " ", name, ": min=", formatFixed(stats.min, 6),
      " median=", formatFixed(stats.median, 6), " max=", formatFixed(stats.max, 6), " ms"
  writeFile(outputDir / (mode & "-" & $elementCount & ".json"), report.pretty() & "\n")

if paramCount() == 4 and paramStr(1) == "--worker":
  worker(paramStr(2), paramStr(3), parseInt(paramStr(4)))
elif paramCount() == 1 and dirExists(paramStr(1)):
  for mode in ["calls", "inline"]:
    for count in [1, 4, 262147]:
      let run = runLockedCommand(@[getAppFilename(), "--worker", mode,
        absolutePath(paramStr(1)), $count], timeoutSec = 60)
      stdout.write(run.stdout)
else:
  quit("Usage: run_packets EXISTING_OUTPUT_DIRECTORY", 2)
