import std/os
import nifty/backend/[irs, irchecks, irvectorizations, irsimdpolicy, engine, memories]

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    offset = 0'i64): ValueId =
  var ins = IrInstruction(op: op, offset: offset, alignment: 4,
    location: NoLocation, arguments: Span(first: int32(f.operands.len), count: int32(args.len)))
  f.operands.add(args)
  result = NoValue
  if op != StoreOp:
    result = ValueId(f.values.len)
    f.values.add(IrValue(valueType: Float32Type))
    ins.results = Span(first: int32(result), count: 1)
  f.instructions.add(ins)
  inc f.blocks[0].instructions.count

proc fixture(): IrModule =
  var f = IrFunction(name: "paired", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType, AddressType, AddressType, AddressType]))
  for _ in 0..<4: f.values.add(IrValue(valueType: AddressType))
  f.blocks = @[IrBlock(parameters: Span(count: 4),
    terminator: IrTerminator(kind: ReturnTerminator, location: NoLocation))]
  let a = f.emit(LoadOp, [ValueId(1)])
  let b = f.emit(LoadOp, [ValueId(1)], 4)
  let c = f.emit(LoadOp, [ValueId(1)], 8)
  let d = f.emit(LoadOp, [ValueId(1)], 12)
  let x = f.emit(AddOp, [a, c])
  let y = f.emit(AddOp, [b, d])
  let u = f.emit(MultiplyOp, [x, c])
  let v = f.emit(MultiplyOp, [y, d])
  discard f.emit(StoreOp, [ValueId(2), u])
  discard f.emit(StoreOp, [ValueId(2), v], 4)
  IrModule(pointerBytes: 8, functions: @[f])

proc main() =
  let oldMode = getEnv("NIFTY_SIMD_POLICY")
  let oldAudit = getEnv("NIFTY_SIMD_AUDIT")
  defer:
    putEnv("NIFTY_SIMD_POLICY", oldMode)
    putEnv("NIFTY_SIMD_AUDIT", oldAudit)
  putEnv("NIFTY_SIMD_AUDIT", "")
  let original = fixture()
  verifyIr(original)
  let saved = original.dumpModule()
  var selected = original.functions[0]
  var stats: FloatPairStats
  doAssert selected.vectorizeFloatPairs(stats=stats.addr)
  doAssert stats.selectedPairs > 0 and stats.estimatedSavings > 0
  var rejected = original.functions[0]
  doAssert not rejected.vectorizeFloatPairs(minSavings=1000)
  doAssert original.dumpModule() == saved
  for mode in ["off", "auto", "strict", "all"]:
    putEnv("NIFTY_SIMD_POLICY", mode)
    var module = original
    module.applySimdPolicy("test")
    verifyIr(module)
    doAssert original.dumpModule() == saved
    if mode == "off": doAssert module.dumpModule() == saved
    if mode in ["auto", "all"]: doAssert module.dumpModule() != saved
    for target in NativeTarget:
      let image = emitNative(module, target)
      doAssert image.bytes.len > 0
      when NativeSupported:
        const local = when Arm64Supported: Arm64Target else: Amd64Target
        if target == local:
          var code = initCodeBuffer(image.bytes)
          type Entry = proc(ctx, args, output, arena: pointer) {.cdecl, raises: [].}
          let entry = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
          for i in -100..100:
            var input = [float32(i)*0.25'f32, float32(i)*(-0.75'f32), 1.5'f32, -3.25'f32]
            var output: array[2, float32]
            entry(nil, input.addr, output.addr, nil)
            doAssert cast[uint32](output[0]) == cast[uint32]((input[0]+input[2])*input[2])
            doAssert cast[uint32](output[1]) == cast[uint32]((input[1]+input[3])*input[3])
          code.release()
  echo "SIMD selection policies preserve scalar results and immutable input IR"

main()
