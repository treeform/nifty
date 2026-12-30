## Opt-in native SIMD selection experiment. Guest scripts cannot set this policy.
## The current native transform packs two float32 expressions, not loop iterations.
import std/[os, json]
import irs, irvectorizations, iroptimizations

proc applySimdPolicy*(module: var IrModule, pipeline: string) =
  let mode = getEnv("NIFTY_SIMD_POLICY", "off")
  let audit = getEnv("NIFTY_SIMD_AUDIT")
  if mode == "off" and audit.len == 0: return
  let minimum = case mode
    of "off", "auto": 1
    of "strict": 3
    of "all": -1000000
    else: raise newException(ValueError, "Unknown experimental SIMD policy: " & mode)
  var details = newJArray()
  var total: FloatPairStats
  var changed, float32Ops, float64Ops, intOps: int
  for index in 0 ..< module.functions.len:
    let original = module.functions[index]
    for ins in original.instructions:
      if ins.op in {AddOp, SubtractOp, MultiplyOp, DivideOp} and ins.results.count == 1:
        case original.values[ins.results.first].valueType
        of Float32Type: inc float32Ops
        of Float64Type: inc float64Ops
        else: inc intOps
    var candidate = original
    var stats: FloatPairStats
    let selected = candidate.vectorizeFloatPairs(minSavings=minimum, stats=stats.addr)
    total.candidates += stats.candidates
    total.legalPairs += stats.legalPairs
    total.components += stats.components
    total.selectedComponents += stats.selectedComponents
    total.selectedPairs += stats.selectedPairs
    total.estimatedSavings += stats.estimatedSavings
    if stats.candidates > 0:
      details.add(%*{"function": original.name, "stats": stats})
    if selected and mode != "off":
      module.functions[index] = move(candidate)
      inc changed
  if changed > 0:
    module.optimizeIr({SimplifyIrConversions, RemoveIrDeadValues})
  if audit.len > 0:
    let record = %*{"pipeline": pipeline, "policy": mode, "minimumSavings": minimum,
      "physicalFloat32LanesUsed": 2, "functions": module.functions.len,
      "changedFunctions": changed, "float32Arithmetic": float32Ops,
      "float64Arithmetic": float64Ops, "integerArithmetic": intOps,
      "stats": total, "details": details}
    let file = open(audit, fmAppend)
    try: file.writeLine($record)
    finally: file.close()
