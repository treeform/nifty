## Exhaustive byte division and boundary/random wider division, including
## negative divisors, exact multiples, and a literal with another live use.
import nifty/backend/[irs, irchecks, iramds, memories, context, amdplans]

proc emit(f: var IrFunction, op: IrOpcode, args: openArray[ValueId],
    kind: IrType, bits = 0'u64, offset = 0, count = 1): ValueId =
  ## Appends one typed operation without running the IR optimizer.
  result = ValueId(f.values.len)
  let first = f.operands.len
  f.operands.add(args)
  for i in 0 ..< count: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, bits: bits, offset: int64(offset),
    alignment: 1, arguments: Span(first: int32(first), count: int32(args.len)),
    results: Span(first: int32(result), count: int32(count))))
  inc f.blocks[0].instructions.count

when defined(amd64):
  type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
  var seed = 917'u64
  proc randomBits(): uint64 =
    ## Supplies deterministic full-width input patterns.
    seed = seed * 6364136223846793005'u64 + 1442695040888963407'u64
    seed
  var checks = 0
  for kind in [Int8Type, UInt8Type, Int16Type, UInt16Type, Int32Type, UInt32Type]:
    let
      signed = kind in {Int8Type, Int16Type, Int32Type}
      width = if kind in {Int8Type, UInt8Type}: 8
        elif kind in {Int16Type, UInt16Type}: 16 else: 32
      mask = (1'u64 shl width) - 1
    var divisors: seq[uint64]
    if width == 8:
      for bits in 1'u64 .. mask: divisors.add(bits)
    else:
      divisors = @[1'u64, 2, 3, 5, 7, 9, 10, 60, 100, 1000,
        mask, mask - 1, (mask shr 1), (mask shr 1) + 2]
      for power in 2 ..< width:
        divisors.add((1'u64 shl power) - 1)
        divisors.add((1'u64 shl power) + 1)
      for i in 0 ..< 64: divisors.add((randomBits() and mask) or 1)
    for bits in divisors:
      let d = integerLiteral(bits, kind)
      doAssert constantDivisionMagnitude(0, kind) == 0
      doAssert constantDivisionMagnitude(1, kind) == 0
      if signed: doAssert constantDivisionMagnitude(uint64.high, kind) == 0
      var f = IrFunction(name: "divide", failureMode: NoFailCall,
        signature: IrSignature(parameters:
          @[AddressType, AddressType, AddressType, AddressType]))
      for i in 0 ..< 4: f.values.add(IrValue(valueType: AddressType))
      f.blocks.add(IrBlock(parameters: Span(first: 0, count: 4)))
      let
        n = f.emit(LoadOp, [ValueId(1)], kind)
        divisor = f.emit(ConstantOp, [], kind, bits = bits)
        q = f.emit(DivideOp, [n, divisor], kind)
        r = f.emit(RemainderOp, [n, divisor], kind)
      discard f.emit(StoreOp, [ValueId(2), q], kind, count = 0)
      discard f.emit(StoreOp, [ValueId(2), r], kind, offset = 8, count = 0)
      if (bits and 1) != 0:
        discard f.emit(StoreOp, [ValueId(2), divisor], kind, offset = 16, count = 0)
      discard f.emit(StoreOp, [ValueId(2), n], kind, offset = 24, count = 0)
      f.blocks[0].terminator = IrTerminator(kind: ReturnTerminator)
      let module = IrModule(pointerBytes: 8, functions: @[f])
      verifyIr(module)
      let image = emitAmd64Ir(module, MaxNativeBytes)
      var memory = initCodeBuffer(image.bytes)
      let invoke = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[0]))
      var inputs: seq[uint64]
      if width == 8:
        for input in 0'u64 .. mask: inputs.add(input)
      else:
        inputs = @[0'u64, 1, mask, mask - 1, mask shr 1, (mask shr 1) + 1]
        let magnitude = if signed and cast[int64](d) < 0: 0'u64 - d else: d
        let maximum = if signed: (mask shr 1) else: mask
        let multiple = maximum - maximum mod magnitude
        for value in [magnitude, multiple]:
          for delta in [-1'i64, 0, 1]:
            inputs.add((value + cast[uint64](delta)) and mask)
            inputs.add((0'u64 - value + cast[uint64](delta)) and mask)
        for i in 0 ..< 128: inputs.add(randomBits() and mask)
      for bits in inputs:
        var
          input = bits
          output: array[40, byte]
          expected: array[40, byte]
          ctx: RuntimeContext
        for value in output.mitems: value = 0xa5
        for value in expected.mitems: value = 0xa5
        let
          n = integerLiteral(bits, kind)
          q = if signed: cast[uint64](cast[int64](n) div cast[int64](d))
            else: n div d
          r = if signed: cast[uint64](cast[int64](n) mod cast[int64](d))
            else: n mod d
        for offset in 0 ..< width div 8:
          expected[offset] = byte((q shr (offset * 8)) and 255)
          expected[8 + offset] = byte((r shr (offset * 8)) and 255)
          if (d and 1) != 0:
            expected[16 + offset] = byte((d shr (offset * 8)) and 255)
          expected[24 + offset] = byte((n shr (offset * 8)) and 255)
        invoke(addr ctx, addr input, addr output, nil)
        doAssert output == expected, $kind & " " & $n & " / " & $d
        inc checks
      memory.release()
  echo "AMD64 narrow constant division/remainder checks: ", checks
