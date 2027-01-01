## Prepares checked native IR while keeping runtime function indices stable.
import nativeplans, nativemaths, backend/[irchecks, irinlines, iroptimizations]
import floatenv

type NativeOptimization* = enum
  NoOptimization, SpeedOptimization

proc optimizeNative*(plan: NativePlan,
    optimization = SpeedOptimization,
    specializeMath = true, fastMultiplyHigh = false,
    directArm64Sqrt = false, inlineConfig = defaultInlineConfig()): NativePlan =
  ## Simplifies storage, expands bounded calls, then cleans the resulting CFG.
  scopeFloats()
  result = plan
  verifyIr(result.module)
  if optimization == SpeedOptimization:
    if specializeMath:
      discard result.specializeNativeMaths(directArm64Sqrt)
    optimizeIr(result.module, fastMultiplyHigh = fastMultiplyHigh)
    var config = inlineConfig
    for round in 0 ..< 3:
      let stats = inlineIr(result.module, config)
      if stats.callsInlined == 0:
        break
      config.maxModuleGrowth -= stats.instructionsAdded
      config.maxCalls -= stats.callsInlined
      optimizeIr(result.module, fastMultiplyHigh = fastMultiplyHigh)
  verifyIr(result.module)

proc optimizeWasm*(plan: NativePlan,
    optimization = SpeedOptimization): NativePlan =
  ## WASM engines optimize per function. Keep larger routines separate so
  ## their hot calls can tier up independently of setup and reporting code.
  var config = defaultInlineConfig()
  config.maxCalleeInstructions = 160
  optimizeNative(plan, optimization, specializeMath = false, inlineConfig = config)
