## Measures the cost of divergence in the experimental eager packet lowering.
import std/[os, monotimes, times, json]
import benchmark_lock
import ../tests/packetbranchfixtures
import nifty/backend/[engine, irpackets, irinlines, iroptimizations, memories, context]

const
  Count = 65539
  Samples = 15

proc worker(mode, distribution, outputDir: string) =
  var module = branchFixture()
  let packet = module.packetizeFloatFunctions(1)
  doAssert packet.accepted, packet.reason
  let vectorEntry = module.functions.len
  module.functions.add(floatMap(1, packet.entry, MaskedPacketTail))
  if mode == "inline":
    for i in 0 ..< 3:
      discard module.inlineIr()
      module.optimizeIr()
  let image = emitNative(module,
    when defined(arm64): Arm64Target else: Amd64Target)
  writeFile(outputDir / (mode & ".ir"), module.dumpModule())
  var code = initCodeBuffer(image.bytes)
  defer: code.release()
  type Entry = proc(context, input, output, count: pointer) {.cdecl, raises: [].}
  let functions = [
    cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0])),
    cast[Entry](cast[uint](code.entry()) + uint(image.offsets[vectorEntry]))]
  var
    ctx: RuntimeContext
    count = uint64(Count)
    input = newSeq[float32](Count)
    reference = newSeq[uint32](Count)
    output = newSeq[uint32](Count)
    measured: array[2, seq[float64]]
    state = 91423'u32
  for i in 0 ..< Count:
    state = state * 1664525'u32 + 1013904223'u32
    let magnitude = float32(i mod 100 + 1) / 16
    input[i] = case distribution
      of "positive": magnitude
      of "negative": -magnitude
      of "alternating": (if (i and 1) == 0: magnitude else: -magnitude)
      else: (if (state shr 31) == 0: magnitude else: -magnitude)
  functions[0](ctx.addr, input[0].addr, reference[0].addr, count.addr)
  functions[1](ctx.addr, input[0].addr, output[0].addr, count.addr)
  doAssert output == reference
  for sample in 0 ..< Samples:
    for position in 0 .. 1:
      let index = (sample + position) mod 2
      let began = getMonoTime()
      functions[index](ctx.addr, input[0].addr, output[0].addr, count.addr)
      measured[index].add(float64((getMonoTime() - began).inNanoseconds) / 1e6)
      doAssert output == reference
  var report = %*{"mode": mode, "distribution": distribution,
    "count": Count, "samples": Samples, "machine_code_bytes": image.bytes.len,
    "results": newJArray()}
  for i, name in ["scalar", "packet"]:
    let stats = summarize(measured[i])
    report["results"].add(%*{"name": name, "min_ms": stats.min,
      "median_ms": stats.median, "max_ms": stats.max, "samples_ms": stats.samples})
    echo mode, " ", distribution, " ", name, ": median=",
      formatFixed(stats.median, 3), " ms"
  writeFile(outputDir / (mode & "-" & distribution & ".json"), report.pretty() & "\n")

if paramCount() == 4 and paramStr(1) == "--worker":
  worker(paramStr(2), paramStr(3), paramStr(4))
elif paramCount() == 1 and dirExists(paramStr(1)):
  for mode in ["calls", "inline"]:
    for distribution in ["positive", "negative", "alternating", "mixed"]:
      let run = runLockedCommand(@[getAppFilename(), "--worker", mode,
        distribution, absolutePath(paramStr(1))], timeoutSec = 60)
      stdout.write(run.stdout)
else:
  quit("Usage: run_packetbranches EXISTING_OUTPUT_DIRECTORY", 2)
