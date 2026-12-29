import nifty/backend/[irs, irchecks, iroptimizations, irmaskedvalues, irinlines,
  engine, context, memories]

proc args(f: var IrFunction, values: openArray[ValueId]): Span =
  result = Span(first: int32(f.operands.len), count: int32(values.len))
  f.operands.add(values)

proc emit(f: var IrFunction, op: IrOpcode, values: openArray[ValueId],
    kind = Int64Type, bits = 0'u64, offset = 0'i64): ValueId =
  result = ValueId(f.values.len)
  let count = if op in {StoreOp, CallOp}: 0'i32 else: 1'i32
  f.instructions.add(IrInstruction(op: op, arguments: f.args(values),
    results: Span(first: int32(result), count: count), bits: bits,
    offset: offset, alignment: 1, conversion: BitcastConversion))
  if count > 0: f.values.add(IrValue(valueType: kind))
  inc f.blocks[^1].instructions.count

proc newBlock(f: var IrFunction, kinds: openArray[IrType] = []): seq[ValueId] =
  let first = int32(f.values.len)
  for kind in kinds:
    result.add(ValueId(f.values.len))
    f.values.add(IrValue(valueType: kind))
  f.blocks.add(IrBlock(parameters: Span(first: first, count: int32(kinds.len)),
    instructions: Span(first: int32(f.instructions.len))))

proc edge(f: var IrFunction, target: int, values: openArray[ValueId] = []): int32 =
  result = int32(f.edges.len)
  f.edges.add(IrEdge(target: BlockId(target), arguments: f.args(values)))

proc jump(f: var IrFunction, target: int, values: openArray[ValueId]) =
  f.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: f.edge(target, values), count: 1))

proc fixture(kind: IrType, bits: int,
    observed, different, effect, narrow: bool, algebra: int): IrModule =
  var f = IrFunction(name: "maskedJoin", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  discard f.newBlock(f.signature.parameters)
  let n = f.emit(LoadOp, [ValueId(1)], kind)
  let flag = f.emit(LoadOp, [ValueId(1)], BoolType, offset = 8)
  let first = f.edge(1)
  discard f.edge(2)
  f.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
    arguments: f.args([flag]), edges: Span(first: first, count: 2))
  discard f.newBlock()
  let amount = f.emit(ConstantOp, [], kind,
    bits = (if different: 1'u64 else: 1'u64 shl bits))
  var shifted = f.emit(AddOp, [n, amount], kind)
  if algebra == 5:
    let three = f.emit(ConstantOp, [], kind, bits = 3)
    let two = f.emit(ConstantOp, [], kind, bits = 2)
    let triple = f.emit(MultiplyOp, [n, three], kind)
    let twice = f.emit(MultiplyOp, [n, two], kind)
    shifted = f.emit(SubtractOp, [triple, twice], kind)
  elif algebra == 6:
    let negative = f.emit(NegateOp, [n], kind)
    shifted = f.emit(NegateOp, [negative], kind)
  if narrow:
    let byteValue = f.emit(ConvertOp, [shifted], UInt8Type)
    f.instructions[^1].conversion = TruncateConversion
    shifted = f.emit(ConvertOp, [byteValue], kind)
    f.instructions[^1].conversion = ZeroExtendConversion
  if effect:
    let marker = f.emit(ConstantOp, [], bits = 117)
    discard f.emit(StoreOp, [ValueId(2), marker], offset = 16)
  f.jump(3, [shifted])
  discard f.newBlock()
  let shift = f.emit(ConstantOp, [], kind, bits = uint64(byteCount(kind, 8) * 8 - 1))
  let mask = f.emit(ConstantOp, [], kind, bits = (1'u64 shl bits) - 1)
  let sign = f.emit(ArithmeticRightOp, [n, shift], kind)
  let bias = f.emit(AndOp, [sign, mask], kind)
  let biased = f.emit(AddOp, [n, bias], kind)
  let wrapped = f.emit(AndOp, [biased, mask], kind)
  let remainder = f.emit(SubtractOp, [wrapped, bias], kind)
  f.jump(3, [remainder])
  let joined = f.newBlock([kind])[0]
  if observed: discard f.emit(StoreOp, [ValueId(2), joined], offset = 8)
  let view = f.emit(ConvertOp, [joined], UInt64Type)
  if byteCount(kind, 8) < 8:
    f.instructions[^1].conversion =
      if kind in {Int8Type, Int16Type, Int32Type}: SignExtendConversion
      else: ZeroExtendConversion
  let finalMask = f.emit(ConstantOp, [], UInt64Type, bits = (1'u64 shl bits) - 1)
  let final = f.emit(AndOp, [view, finalMask], UInt64Type)
  discard f.emit(StoreOp, [ValueId(2), final])
  f.blocks[^1].terminator.kind = ReturnTerminator
  IrModule(pointerBytes: 8, functions: @[f])

var inputs = @[0'u64, 1, 127, 128, 255, 256, 65535, 65536,
  0x7fffffff'u64, 0x80000000'u64, 0xffffffff'u64, 0x100000000'u64,
  0x7fffffffffffffff'u64, 0x8000000000000000'u64, uint64.high]
var state = 0x53c7a912'u64
for i in 0 ..< 10000:
  state = state * 6364136223846793005'u64 + 1442695040888963407'u64
  inputs.add(state)
proc check(kind: IrType, bits, mode: int): int =
  let observed = mode == 1
  let different = mode == 2
  let effect = mode == 3
  let narrow = mode == 4
  let replaceable = not observed and not different and (not narrow or bits <= 8)
  let original = fixture(kind, bits, observed, different, effect, narrow, mode)
  verifyIr(original)
  let aliases = original.functions[0].maskedParameterAliases()
  doAssert (aliases.len > 0) == replaceable
  var optimized = original
  discard optimized.foldMaskedParameters()
  verifyIr(optimized)
  if replaceable and not effect:
    doAssert optimized.functions[0].blocks.len == 1
  else:
    doAssert optimized.functions[0].blocks.len > 1
  for target in NativeTarget:
    let before = emitNative(original, target)
    let after = emitNative(optimized, target)
    when defined(amd64) or defined(arm64):
      let native = when defined(amd64): Amd64Target else: Arm64Target
      if target == native:
        var a = initCodeBuffer(before.bytes)
        var b = initCodeBuffer(after.bytes)
        var ctx: RuntimeContext
        type Entry = proc(ctx, input, output, reserved: pointer) {.cdecl, raises: [].}
        let runA = cast[Entry](cast[uint](a.entry()) + uint(before.offsets[0]))
        let runB = cast[Entry](cast[uint](b.entry()) + uint(after.offsets[0]))
        for n in inputs:
          for flag in [0'u64, 1]:
            var input = [n, flag]
            var expected, actual: array[3, uint64]
            runA(ctx.addr, input.addr, expected.addr, nil)
            runB(ctx.addr, input.addr, actual.addr, nil)
            doAssert actual == expected
            doAssert input == [n, flag]
            let value = if narrow and flag == 1: n and 255
              elif different and flag == 1: n + 1 else: n
            doAssert actual[0] == (value and ((1'u64 shl bits) - 1))
            doAssert actual[2] == (if effect and flag == 1: 117'u64 else: 0'u64)
            inc result
        a.release()
        b.release()

var checks = 0
for kind in [Int8Type, UInt8Type, Int16Type, UInt16Type,
    Int32Type, UInt32Type, Int64Type, UInt64Type]:
  for bits in [1, 7, 8, 16, 31, 32, 63]:
    if bits >= int(byteCount(kind, 8)) * 8: continue
    for mode in 0 .. 6:
      if mode == 4 and byteCount(kind, 8) == 1: continue
      checks += check(kind, bits, mode)
block:
  # A normalization helper becomes small enough to inline only after folding.
  let helper = fixture(Int64Type, 32, false, false, false, false, 0).functions[0]
  var caller = IrFunction(name: "callMaskedJoin", failureMode: NoFailCall,
    signature: helper.signature)
  let parameters = caller.newBlock(caller.signature.parameters)
  discard caller.emit(CallOp, parameters)
  caller.instructions[^1].target = 1
  caller.blocks[^1].terminator.kind = ReturnTerminator
  let original = IrModule(pointerBytes: 8, functions: @[caller, helper])
  verifyIr(original)
  var optimized = original
  var config = defaultInlineConfig()
  config.maxCalleeInstructions = 16
  config.maxCalleeBlocks = 2
  config.maxCalleeSlots = 4
  doAssert optimized.inlineIr(config).callsInlined == 0
  let shortened = optimized.foldMaskedParameters()
  doAssert shortened == @[false, true]
  let folded = optimized.dumpModule()
  config.onlyCallees = @[false, false]
  doAssert optimized.inlineIr(config).callsInlined == 0
  doAssert optimized.dumpModule() == folded
  config.onlyCallees = shortened
  doAssert optimized.inlineIr(config).callsInlined == 1
  doAssert optimized.functions.len == original.functions.len
  verifyIr(optimized)
  for target in NativeTarget:
    let before = emitNative(original, target)
    let after = emitNative(optimized, target)
    when defined(amd64) or defined(arm64):
      let native = when defined(amd64): Amd64Target else: Arm64Target
      if target == native:
        var a = initCodeBuffer(before.bytes)
        var b = initCodeBuffer(after.bytes)
        var ctx: RuntimeContext
        type Entry = proc(ctx, input, output, reserved: pointer) {.cdecl, raises: [].}
        let runA = cast[Entry](cast[uint](a.entry()) + uint(before.offsets[0]))
        let runB = cast[Entry](cast[uint](b.entry()) + uint(after.offsets[0]))
        for n in inputs:
          for flag in [0'u64, 1]:
            var input = [n, flag]
            var expected, actual: array[3, uint64]
            runA(ctx.addr, input.addr, expected.addr, nil)
            runB(ctx.addr, input.addr, actual.addr, nil)
            doAssert actual == expected
            doAssert actual[0] == (n and 0xffffffff'u64)
            doAssert input == [n, flag]
            inc checks
        a.release()
        b.release()
block:
  # A loop-carried low-byte value is not a dominating replacement for itself.
  var f = IrFunction(name: "maskedCycle", failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  discard f.newBlock(f.signature.parameters)
  let n = f.emit(LoadOp, [ValueId(1)])
  let zero = f.emit(ConstantOp, [])
  f.jump(1, [n, zero])
  let state = f.newBlock([Int64Type, Int64Type])
  let mask = f.emit(ConstantOp, [], bits = 255)
  let value = f.emit(AndOp, [state[0], mask])
  discard f.emit(StoreOp, [ValueId(2), value])
  let amount = f.emit(ConstantOp, [], bits = 256)
  let next = f.emit(AddOp, [state[0], amount])
  let one = f.emit(ConstantOp, [], bits = 1)
  let count = f.emit(AddOp, [state[1], one])
  let limit = f.emit(ConstantOp, [], bits = 3)
  let condition = f.emit(CompareOp, [count, limit], BoolType)
  f.instructions[^1].comparison = LessComparison
  let first = f.edge(1, [next, count])
  discard f.edge(2)
  f.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: f.args([condition]), edges: Span(first: first, count: 2))
  discard f.newBlock()
  f.blocks[^1].terminator.kind = ReturnTerminator
  let module = IrModule(pointerBytes: 8, functions: @[f])
  verifyIr(module)
  doAssert f.maskedParameterAliases().len == 0
  for target in NativeTarget: discard emitNative(module, target)
echo "Masked join exact-value and effect cases: ", checks
