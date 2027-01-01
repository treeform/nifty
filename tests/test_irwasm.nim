## Exercises the WASM selector directly, independently of source lowering.
import
  std/[os, osproc, strutils],
  nifty/[nativeplans, nativeoptimizations],
  nifty/backend/[common, irs, irwasms, wasmbinaries, wasmmodules]

proc runtimeBytes(): string =
  ## Builds a tiny bounded memory64/table64 runtime for selector tests.
  result = "\0asm\x01\0\0\0"
  var section = ""
  section.unsigned(5)
  section.add(signature([I64, I64]))
  section.add(signature([I64, I64, I64, I64, I64]))
  section.add(signature([]))
  section.add(signature([], I64))
  section.add(signature([I64, F32], F32))
  result.section(1, section)
  section = ""
  section.unsigned(5)
  for index in 0 ..< 5:
    section.unsigned(index)
  result.section(3, section)
  section = "\x01\x70\x05\x01\x01"
  result.section(4, section)
  section = "\x01\x05"
  section.unsigned(90)
  section.unsigned(131072)
  result.section(5, section)
  section = "\x02"
  for address in [1024, 1024 + 1024 * 1024]:
    section.op(I64)
    section.op(0)
    section.constant(address)
    section.op(0x0b)
  result.section(6, section)
  section = ""
  section.unsigned(8)
  for item in [("nifty_entry", 0, 0), ("nifty_dispatch", 0, 1),
      ("nifty_stack_failure", 0, 2), ("_start", 0, 3),
      ("test_host", 0, 4), ("nifty_metadata", 3, 0),
      ("nifty_stack", 3, 1), ("memory", 2, 0)]:
    section.name(item[0])
    section.op(item[1])
    section.unsigned(item[2])
  result.section(7, section)
  result.section(9, "\0")
  var code = ""
  code.constant(16)
  code.constant(32)
  code.memory(0x37)
  code.constant(16)
  code.constant(1234)
  code.indexed(0x10, 0)
  code.constant(32)
  code.memory(0x29)
  section = "\x05"
  section.add(body("", []))
  # Mark the output whenever a call reaches the mock dispatcher.
  var dispatch = ""
  dispatch.indexed(0x20, 4)
  dispatch.constant(99)
  dispatch.memory(0x37)
  section.add(body(dispatch, []))
  section.add(body("\x00", []))
  section.add(body(code, []))
  code = ""
  code.indexed(0x20, 1)
  section.add(body(code, []))
  result.section(10, section)
  result.section(11, "\0")

proc function(parameters, returns: seq[IrType], directOnly = false): IrFunction =
  ## Creates an entry block with its declared signature parameters.
  result = IrFunction(failureMode: NoFailCall, directOnly: directOnly,
    signature: IrSignature(parameters: parameters, returns: returns))
  for kind in parameters:
    result.values.add(IrValue(valueType: kind))
  result.blocks.add(IrBlock(parameters: Span(count: int32(parameters.len))))

proc emit(fn: var IrFunction, op: IrOpcode, kinds: openArray[IrType],
    arguments: openArray[ValueId], bits = 0'u64, target = 0,
    conversion = BitcastConversion, byteCount = 0): seq[ValueId] =
  ## Appends one explicitly typed raw IR instruction.
  var item = IrInstruction(op: op, bits: bits, target: int32(target),
    conversion: conversion, byteCount: int32(byteCount), alignment: 1,
    results: Span(first: int32(fn.values.len), count: int32(kinds.len)),
    arguments: Span(first: int32(fn.operands.len),
      count: int32(arguments.len)))
  for kind in kinds:
    result.add(ValueId(fn.values.len))
    fn.values.add(IrValue(valueType: kind))
  fn.operands.add(arguments)
  fn.instructions.add(item)
  inc fn.blocks[^1].instructions.count

proc constant(fn: var IrFunction, kind: IrType, bits: uint64): ValueId =
  ## Defines a literal without involving the language frontend.
  fn.emit(ConstantOp, [kind], [], bits)[0]

proc finish(fn: var IrFunction, returns: openArray[ValueId] = []) =
  ## Terminates the current block with explicit result operands.
  fn.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator,
    arguments: Span(first: int32(fn.operands.len), count: int32(returns.len)))
  fn.operands.add(returns)

proc moduleForTest(): IrModule =
  ## Selects entry one so an accidental function-zero wrapper traps.
  result.pointerBytes = 8
  var trap = function(@[AddressType, AddressType, AddressType, AddressType], @[])
  trap.blocks[0].terminator.kind = UnreachableTerminator
  result.functions.add(trap)
  result.functions.add(function(
    @[AddressType, AddressType, AddressType, AddressType], @[]))
  result.globals.add(IrGlobal(bytes: Span(count: 8), alignment: 8))
  result.data = newSeq[system.byte](8)

proc storeResult(module: var IrModule, value: ValueId) =
  ## Stores the selected scalar result through RuntimeContext.globals.
  let address = module.functions[1].emit(GlobalAddressOp,
    [AddressType], [])[0]
  discard module.functions[1].emit(StoreOp, [], [address, value])
  module.functions[1].finish()

let runtime = parseModule(runtimeBytes())
let runner = findExe("wasmtime")
var sequence = 0

block:
  # Volatile stores keep the instruction counts stable through cleanup.
  # Size the caller so the normal growth limit admits either callee.
  proc stores(fn: var IrFunction, count: int) =
    let value = fn.constant(Int64Type, 3)
    for i in 1 ..< count:
      discard fn.emit(StoreOp, [], [ValueId(1), value])
      fn.instructions[^1].volatile = true

  proc calls(plan: NativePlan): int =
    let fn = plan.module.functions[1]
    for data in fn.blocks:
      for i in data.instructions.indices:
        if fn.instructions[i].op == CallOp:
          inc result

  for size in [160, 161]:
    var
      module = moduleForTest()
      callee = function(@[AddressType, AddressType], @[])
    callee.stores(size)
    callee.finish()
    module.functions.add(callee)
    module.functions[1].stores(32)
    discard module.functions[1].emit(CallOp, [], [ValueId(0), ValueId(1)], target = 2)
    module.functions[1].finish()
    let plan = NativePlan(module: module)
    doAssert plan.optimizeWasm(NoOptimization).calls == 1
    doAssert plan.optimizeWasm(SpeedOptimization).calls == int(size > 160)
    doAssert plan.optimizeNative(SpeedOptimization).calls == 0

proc execute(module: IrModule, expected: int64,
    symbols: seq[string] = @[], containers: seq[WasmContainer] = @[],
    divideByZero = false): string =
  ## Validates and executes the filled binary with a real WASM64 engine.
  let image = emitWasmIr(module, runtime, 1, symbols, containers = containers)
  result = filledModule(runtime, image.bodies, "", image.types,
    image.indirectTypes, tableEntries = image.offsets.len)
  if runner.len == 0:
    return
  inc sequence
  let path = getTempDir() / ("nifty-irwasm-" & $getCurrentProcessId() &
    "-" & $sequence & ".wasm")
  writeFile(path, result)
  defer: removeFile(path)
  let execution = execCmdEx(quoteShell(runner) & " run --invoke _start " &
    quoteShell(path))
  if divideByZero:
    doAssert execution.exitCode != 0 and "integer divide by zero" in execution.output,
      execution.output
    return
  doAssert execution.exitCode == 0, execution.output
  doAssert execution.output.strip().splitLines()[^1] == $expected,
    execution.output

var arena = moduleForTest()
arena.storeResult(ValueId(3))
discard arena.execute(1234)

var edited = moduleForTest()
let changed = edited.functions[1].constant(Int64Type, 5678)
edited.storeResult(changed)
doAssert arena.execute(1234) != edited.execute(5678)

# Round-trip raw constants through reinterpretation. In particular a host
# float conversion must not quiet a signaling NaN or change its payload.
for (kind, bits, encoded) in [
    (Float32Type, 0x80000000'u64, "\x43\0\0\0\x80"),
    (Float32Type, 0xdeadbeef7f800123'u64, "\x43\x23\x01\x80\x7f"),
    (Float32Type, 1'u64, "\x43\x01\0\0\0"),
    (Float64Type, 0x8000000000000000'u64, "\x44\0\0\0\0\0\0\0\x80"),
    (Float64Type, 0xfff0000000000123'u64, "\x44\x23\x01\0\0\0\0\xf0\xff"),
    (Float64Type, 0x7ff800000000abcd'u64, "\x44\xcd\xab\0\0\0\0\xf8\x7f")]:
  var m = moduleForTest()
  var fn = m.functions[1]
  let x = fn.constant(kind, bits)
  let single = kind == Float32Type
  let raw = fn.emit(ConvertOp, [if single: UInt32Type else: UInt64Type], [x])[0]
  let value = if single:
      fn.emit(ConvertOp, [UInt64Type], [raw], conversion = ZeroExtendConversion)[0]
    else: raw
  m.functions[1] = fn
  m.storeResult(value)
  doAssert encoded in emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  discard m.execute(if single: int64(bits and 0xffffffff'u64) else: cast[int64](bits))

block:
  # Keep the shared float in a local and put the single-use right operand
  # after the load. Reversing either subtraction would change the result.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    shared = fn.constant(Float64Type, cast[uint64](4.5))
    rhs = fn.constant(Float64Type, cast[uint64](1.25))
    address = fn.emit(GlobalAddressOp, [AddressType], [])[0]
    x = fn.emit(LoadOp, [Float64Type], [address])[0]
    diff = fn.emit(SubtractOp, [Float64Type], [x, rhs])[0]
    sub = fn.emit(SubtractOp, [Float64Type], [shared, diff])[0]
    total = fn.emit(AddOp, [Float64Type], [sub, shared])[0]
    raw = fn.emit(ConvertOp, [Int64Type], [total])[0]
  m.functions[1] = fn
  m.storeResult(raw)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  var encoded = ""
  encoded.floating(4.5)
  doAssert code.count(encoded) == 1
  encoded.setLen(0)
  encoded.memory(0x2b)
  encoded.floating(1.25)
  encoded.op(0xa1)
  doAssert encoded in code
  discard m.execute(cast[int64](10.25))

block:
  # The large right operand is defined first. Keep the load on the stack
  # and materialize the literal after it, preserving subtraction order.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    large = fn.constant(Int64Type, 123456789)
    address = fn.emit(GlobalAddressOp, [AddressType], [])[0]
    x = fn.emit(LoadOp, [Int64Type], [address])[0]
    difference = fn.emit(SubtractOp, [Int64Type], [x, large])[0]
  m.functions[1] = fn
  m.storeResult(difference)
  var encoded = ""
  encoded.memory(0x29)
  encoded.constant(123456789)
  encoded.op(0x7d)
  doAssert encoded in emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  discard m.execute(-123456789)

block:
  # A tree of single-use values needs no intermediate local.set/local.get.
  var arithmetic = moduleForTest()
  var fn = arithmetic.functions[1]
  let
    a = fn.constant(Int64Type, 7)
    b = fn.constant(Int64Type, 3)
    diff = fn.emit(SubtractOp, [Int64Type], [a, b])[0]
    factor = fn.constant(Int64Type, 2)
    product = fn.emit(MultiplyOp, [Int64Type], [diff, factor])[0]
  arithmetic.functions[1] = fn
  arithmetic.storeResult(product)
  let code = emitWasmIr(arithmetic, runtime, 1, @[]).bodies[^1]
  doAssert "\x42\x07\x42\x03\x7d\x42\x01\x86" in code
  discard arithmetic.execute(8)

block:
  # A shared scale on the left must not displace a stacked right operand.
  # Use it again on the right, with a product that wraps modulo 2^64.
  var scaled = moduleForTest()
  var fn = scaled.functions[1]
  let
    scale = fn.constant(UInt64Type, 4)
    high = fn.constant(UInt64Type, 0x4000000000000000'u64)
    plus = fn.emit(AddOp, [UInt64Type], [high, scale])[0]
    first = fn.emit(MultiplyOp, [UInt64Type], [scale, plus])[0]
    second = fn.emit(MultiplyOp, [UInt64Type], [first, scale])[0]
    sum = fn.emit(AddOp, [UInt64Type], [second, first])[0]
  scaled.functions[1] = fn
  scaled.storeResult(sum)
  let code = emitWasmIr(scaled, runtime, 1, @[]).bodies[^1]
  doAssert "\x42\x04\x7c\x42\x02\x86" in code
  doAssert code.count("\x42\x02\x86") == 2
  discard scaled.execute(80)

for (factor, expected) in [(0'i64, 0'i64), (1'i64, 7'i64), (-4'i64, -28'i64),
    (3'i64, 21'i64), (4096'i64, 28672'i64), (8192'i64, 57344'i64)]:
  var multiply = moduleForTest()
  var fn = multiply.functions[1]
  let
    x = fn.constant(Int64Type, 7)
    y = fn.constant(Int64Type, cast[uint64](factor))
    product = fn.emit(MultiplyOp, [Int64Type], [x, y])[0]
  multiply.functions[1] = fn
  multiply.storeResult(product)
  discard multiply.execute(expected)

block:
  # Preserve operand order when only the right side is on top. The reused
  # value must still be available after the subtraction.
  var order = moduleForTest()
  var fn = order.functions[1]
  let
    base = fn.constant(Int64Type, 9)
    sub = fn.constant(Int64Type, 4)
    diff = fn.emit(SubtractOp, [Int64Type], [base, sub])[0]
    product = fn.emit(MultiplyOp, [Int64Type], [base, diff])[0]
  order.functions[1] = fn
  order.storeResult(product)
  discard order.execute(45)

var division = moduleForTest()
let
  minimum = division.functions[1].constant(Int64Type, cast[uint64](int64.low))
  negative = division.functions[1].constant(Int64Type, uint64.high)
  quotient = division.functions[1].emit(DivideOp, [Int64Type],
    [minimum, negative])[0]
division.storeResult(quotient)
discard division.execute(int64.low)

block:
  # An add hides a literal from the selector without changing its value.
  proc checkDivide(a, b, expected: int64, dynamicLeft, dynamicRight: bool,
      kind = Int64Type) =
    var m = moduleForTest()
    var fn = m.functions[1]
    let zero = fn.constant(kind, 0)
    var
      x = fn.constant(kind, cast[uint64](a))
      y = fn.constant(kind, cast[uint64](b))
    if dynamicLeft: x = fn.emit(AddOp, [kind], [x, zero])[0]
    if dynamicRight: y = fn.emit(AddOp, [kind], [y, zero])[0]
    var q = fn.emit(DivideOp, [kind], [x, y])[0]
    if kind != Int64Type:
      q = fn.emit(ConvertOp, [Int64Type], [q], conversion = SignExtendConversion)[0]
    m.functions[1] = fn
    m.storeResult(q)
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    doAssert "\x1a\x1a" notin code
    doAssert ("\x42\x7f\x51\x04\x7e" in code) ==
      (kind == Int64Type and (dynamicRight or b == int64.low) and
       (dynamicLeft or a == int64.low))
    if dynamicLeft and not dynamicRight and b == -1:
      doAssert "\x7c\x42\x7f\x7e" in code
    discard m.execute(expected, divideByZero = b == 0)

  for dynamic in [false, true]:
    checkDivide(int64.low, -1, int64.low, true, dynamic)
    checkDivide(-17, 3, -5, true, dynamic)
    checkDivide(17, -3, -5, dynamic, true)
    checkDivide(7, 0, 0, true, dynamic)
  checkDivide(int64.low, -1, int64.low, false, true)
  checkDivide(int64.low, int64.low, 1, true, false)
  checkDivide(int32.low, -1, int32.low, true, true, Int32Type)

var highProduct = moduleForTest()
var differences = highProduct.functions[1].constant(UInt64Type, 0)
for (a, b, expected) in [
    (0'u64, uint64.high, 0'u64),
    (uint64.high, uint64.high, uint64.high - 1),
    (0x8000000000000000'u64, 2'u64, 1'u64),
    (0xffffffff'u64, 0xffffffff'u64, 0'u64),
    (0x12345678abcdef01'u64, 0xfedcba9876543210'u64, 0x121fa00ae87b192d'u64)]:
  let
    left = highProduct.functions[1].constant(UInt64Type, a)
    right = highProduct.functions[1].constant(UInt64Type, b)
    upper = highProduct.functions[1].emit(MultiplyHighOp, [UInt64Type], [left, right])[0]
    wanted = highProduct.functions[1].constant(UInt64Type, expected)
    difference = highProduct.functions[1].emit(XorOp, [UInt64Type], [upper, wanted])[0]
  differences = highProduct.functions[1].emit(OrOp, [UInt64Type], [differences, difference])[0]
highProduct.storeResult(differences)
discard highProduct.execute(0)

var narrow = moduleForTest()
let
  byteValue = narrow.functions[1].constant(UInt8Type, 511)
  widened = narrow.functions[1].emit(ConvertOp, [UInt64Type], [byteValue],
    conversion = ZeroExtendConversion)[0]
narrow.storeResult(widened)
discard narrow.execute(255)

var signedByte = moduleForTest()
let
  byteValueSigned = signedByte.functions[1].constant(Int8Type, 255)
  widenedSigned = signedByte.functions[1].emit(ConvertOp, [Int64Type],
    [byteValueSigned], conversion = SignExtendConversion)[0]
signedByte.storeResult(widenedSigned)
discard signedByte.execute(-1)

# Use each narrow value twice so the code distinguishes rematerialization
# from storing a shared constant in a local. Include noncanonical high bits.
for (kind, bits, expected) in [
    (BoolType, 2'u64, 0'i64), (BoolType, uint64.high, 1'i64),
    (CharType, 511'u64, 255'i64), (UInt8Type, 257'u64, 1'i64),
    (Int8Type, 128'u64, -128'i64), (Int16Type, 0xe000'u64, -8192'i64),
    (UInt16Type, 0x11fff'u64, 8191'i64), (Int32Type, 0xffffdfff'u64, -8193'i64),
    (UInt32Type, 8192'u64, 8192'i64), (UInt32Type, uint64.high, 4294967295'i64),
    (Int32Type, 0xf8000000'u64, -134_217_728'i64),
    (Int32Type, 0xf7ffffff'u64, -134_217_729'i64),
    (UInt32Type, 134_217_727'u64, 134_217_727'i64),
    (UInt32Type, 134_217_728'u64, 134_217_728'i64)]:
  var module = moduleForTest()
  var fn = module.functions[1]
  let
    value = fn.constant(kind, bits)
    conversion = if expected < 0: SignExtendConversion else: ZeroExtendConversion
    a = fn.emit(ConvertOp, [Int64Type], [value], conversion = conversion)[0]
    b = fn.emit(ConvertOp, [Int64Type], [value], conversion = conversion)[0]
    total = fn.emit(AddOp, [Int64Type], [a, b])[0]
  module.functions[1] = fn
  module.storeResult(total)
  let code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  var encoded = ""
  encoded.constant(expected)
  # The encoding includes the opcode plus the signed LEB128 payload.
  doAssert code.count(encoded) == (if encoded.len <= 5: 2 else: 1)
  discard module.execute(expected * 2)

block:
  # Three uses still share a four-byte payload in a local.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    value = fn.constant(Int64Type, 10_000_000)
    twice = fn.emit(AddOp, [Int64Type], [value, value])[0]
    total = fn.emit(AddOp, [Int64Type], [twice, value])[0]
  m.functions[1] = fn
  m.storeResult(total)
  var encoded = ""
  encoded.constant(10_000_000)
  doAssert emitWasmIr(m, runtime, 1, @[]).bodies[^1].count(encoded) == 1
  discard m.execute(30_000_000)

block:
  # A clamp reads each bound once for the comparison and once for the
  # select. Both bounds start in the false arm. Put each bound first
  # and complement the integer predicate to preserve the result.
  for input in [-1_000_001'i64, -1_000_000, 0, 1_000_000, 1_000_001]:
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      address = fn.emit(GlobalAddressOp, [AddressType], [])[0]
      initial = fn.constant(Int64Type, cast[uint64](input))
    discard fn.emit(StoreOp, [], [address, initial])
    let
      x = fn.emit(LoadOp, [Int64Type], [address])[0]
      lo = fn.constant(Int64Type, cast[uint64](-1_000_000'i64))
      hi = fn.constant(Int64Type, 1_000_000)
      atLeastLo = fn.emit(CompareOp, [BoolType], [lo, x])[0]
    fn.instructions[^1].comparison = LessEqualComparison
    let
      lower = fn.emit(SelectOp, [Int64Type], [atLeastLo, x, lo])[0]
      atMostHi = fn.emit(CompareOp, [BoolType], [hi, lower])[0]
    fn.instructions[^1].comparison = GreaterEqualComparison
    let bounded = fn.emit(SelectOp, [Int64Type], [atMostHi, lower, hi])[0]
    m.functions[1] = fn
    m.storeResult(bounded)
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    doAssert "\x55\x1b" in code and "\x53\x1b" in code
    discard m.execute(clamp(input, -1_000_000'i64, 1_000_000'i64))

# Combine static displacements with wrapping i64 arithmetic, even if
# the folded address would not be a valid memory access.
for (index, displacement, expected) in [
    (7'i64, -7'i64, 0'i64), (-5'i64, 12'i64, 7'i64),
    (1'i64, int64.high, int64.low), (-1'i64, int64.low, int64.high)]:
  var module = moduleForTest()
  var fn = module.functions[1]
  let
    base = fn.constant(AddressType, 0)
    delta = fn.constant(Int64Type, cast[uint64](index))
    address = fn.emit(OffsetAddressOp, [AddressType], [base, delta])[0]
  fn.instructions[^1].offset = displacement
  let value = fn.emit(ConvertOp, [Int64Type], [address])[0]
  module.functions[1] = fn
  module.storeResult(value)
  let code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  doAssert code.count("\x7c") == int(expected != 0)
  discard module.execute(expected)

for shared in [false, true]:
  # Sink the array displacement past a dynamic index only if the array
  # pointer is private. Read back via an independently addressed load.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    ctx = ValueId(0)
    input = fn.constant(Int64Type, 73)
    step = fn.constant(Int64Type, 8)
  discard fn.emit(StoreOp, [], [ctx, step])
  fn.instructions[^1].offset = 128
  let index = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 128
  fn.instructions[^1].volatile = true
  let
    delta = fn.constant(Int64Type, 64)
    base = fn.emit(OffsetAddressOp, [AddressType], [ctx, delta])[0]
  if shared:
    discard fn.emit(StoreOp, [], [base, step])
    fn.instructions[^1].volatile = true
  let row = fn.emit(OffsetAddressOp, [AddressType], [base, index])[0]
  discard fn.emit(StoreOp, [], [row, input])
  fn.instructions[^1].offset = 88
  let value = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 160
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x42\xc0\x00\x7c" in code) == shared
  doAssert ("\x42\xd8\x00\x7c" in code) == shared
  doAssert ("\x42\x98\x01\x7c" in code) == not shared
  discard m.execute(73)

block:
  # Two large displacements wrap to +16, the address of the output word
  # relative to the context. The index is a single-use, long literal.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    input = fn.constant(Int64Type, 42)
    delta = fn.constant(Int64Type, uint64(int64.high))
    base = fn.emit(OffsetAddressOp, [AddressType], [ValueId(0), delta])[0]
  fn.instructions[^1].offset = 18
  discard fn.emit(StoreOp, [], [ValueId(0), input])
  fn.instructions[^1].offset = 16
  let value = fn.emit(LoadOp, [Int64Type], [base])[0]
  fn.instructions[^1].offset = int64.high
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert code.count("\x42\x10\x7c") == 1
  discard m.execute(42)

block:
  # Fold a global offset and a field offset, keeping the original
  # globals pointer even if the context changes between the two.
  var m = moduleForTest()
  m.storageTypes = @[
    IrStorage(kind: ScalarStorage, scalar: Int64Type, byteCount: 8, alignment: 8),
    IrStorage(name: "Pair", kind: StructStorage, byteCount: 16, alignment: 8,
      fields: Span(count: 2))]
  m.fields = @[
    IrField(name: "a", storage: 1), IrField(name: "b", storage: 1, offset: 8)]
  m.data.setLen(24)
  m.globals.add(IrGlobal(bytes: Span(first: 8, count: 16), alignment: 8,
    offset: 8, storage: 2))
  var fn = m.functions[1]
  let
    ctx = ValueId(0)
    input = fn.constant(Int64Type, 91)
    other = fn.constant(Int64Type, 256)
    globals = fn.constant(Int64Type, 32)
  discard fn.emit(StoreOp, [], [ctx, input])
  fn.instructions[^1].offset = 32
  let base = fn.emit(GlobalAddressOp, [AddressType], [], target = 1)[0]
  fn.values[int32(base)].storage = 2
  discard fn.emit(StoreOp, [], [ctx, other])
  fn.instructions[^1].volatile = true
  let field = fn.emit(FieldAddressOp, [AddressType], [base], target = 1)[0]
  fn.values[int32(field)].storage = 1
  let value = fn.emit(LoadOp, [Int64Type], [field])[0]
  discard fn.emit(StoreOp, [], [ctx, globals])
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x42\x08\x7c" notin code
  doAssert "\x42\x10\x7c" in code
  discard m.execute(91)

block:
  # Store and reload through a bit-preserving context alias. The memory
  # offset has two LEB bytes. A negative offset must still use i64.add.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    bits = fn.emit(ConvertOp, [UInt64Type], [ValueId(0)])[0]
    ctx = fn.emit(ConvertOp, [AddressType], [bits])[0]
    input = fn.constant(Int64Type, 123)
  for offset in [136'i64, -8]:
    discard fn.emit(StoreOp, [], [ctx, input])
    fn.instructions[^1].offset = offset
    fn.instructions[^1].volatile = true
  let a = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 136
  let b = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = -8
  let total = fn.emit(AddOp, [Int64Type], [a, b])[0]
  m.functions[1] = fn
  m.storeResult(total)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x37\x00\x88\x01" in code
  doAssert "\x29\x00\x88\x01" in code
  doAssert code.count("\x42\x78\x7c") == 2
  discard m.execute(246)

block:
  # SIMD loads and stores have their own memory immediate and lane layout.
  var m = moduleForTest()
  var fn = m.functions[1]
  let value = fn.constant(Float32x2Type, 0x4080000040400000'u64)
  discard fn.emit(StoreOp, [], [ValueId(0), value])
  fn.instructions[^1].offset = 24
  let pair = fn.emit(LoadOp, [Float32x2Type], [ValueId(0)])[0]
  fn.instructions[^1].offset = 24
  let
    sum = fn.emit(VectorSumOp, [Float32Type], [pair])[0]
    x = fn.emit(ConvertOp, [Int64Type], [sum], conversion = FloatIntegerConversion)[0]
  m.functions[1] = fn
  m.storeResult(x)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\xfd\x5b\x00\x18\x00" in code
  doAssert "\xfd\x5d\x00\x18" in code
  discard m.execute(7)

for indirectCall in [false, true]:
  # Passing an arbitrary address as the callee's first argument must not
  # change wrapping addition into an out-of-bounds memory immediate.
  var m = moduleForTest()
  var callee = function(@[AddressType], @[Int64Type])
  let loaded = callee.emit(LoadOp, [Int64Type], [ValueId(0)])[0]
  callee.instructions[^1].offset = 17
  callee.finish([loaded])
  m.functions.add(callee)
  var fn = m.functions[1]
  let address = fn.constant(AddressType, uint64.high)
  let resultValue = if indirectCall:
      m.signatures.add(callee.signature)
      let index = fn.constant(AddressType, uint64(runtime.tableSize + 2))
      fn.emit(IndirectCallOp, [Int64Type], [index, address])[0]
    else:
      fn.emit(CallOp, [Int64Type], [address], target = 2)[0]
  m.functions[1] = fn
  m.storeResult(resultValue)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x42\x11\x7c\x29\x00\x00" in code
  discard m.execute(32) # -1 + 17 wraps to the globals pointer at 16.

for variant in ["slots", "small", "raw", "indirect", "public"]:
  # A field of a caller's frame can use a memory immediate only when
  # every path into the callee gives it a large enough slot.
  var m = moduleForTest()
  var callee = function(@[AddressType, AddressType], @[Int64Type],
    directOnly = variant != "public")
  let
    delta = callee.constant(Int64Type, 17)
    field = callee.emit(OffsetAddressOp, [AddressType], [ValueId(1), delta])[0]
    value = callee.emit(LoadOp, [Int64Type], [field])[0]
  callee.instructions[^1].volatile = true
  callee.finish([value])
  m.functions.add(callee)
  var fn = m.functions[1]
  fn.slots.add(IrSlot(byteCount: 40, alignment: 8))
  fn.slots.add(IrSlot(byteCount: (if variant == "small": 17 else: 32), alignment: 8))
  let
    slot = fn.emit(SlotAddressOp, [AddressType], [])[0]
    other = fn.emit(SlotAddressOp, [AddressType], [], target = 1)[0]
    input = fn.constant(Int64Type, 75)
  discard fn.emit(StoreOp, [], [slot, input])
  fn.instructions[^1].offset = 17
  let first = fn.emit(CallOp, [Int64Type], [ValueId(0), slot], target = 2)[0]
  let second = if variant in ["raw", "indirect"]:
      # -1 + 17 wraps to the globals pointer at 16.
      let raw = fn.constant(AddressType, uint64.high)
      if variant == "indirect":
        m.signatures.add(callee.signature)
        let index = fn.constant(AddressType, uint64(runtime.tableSize + 2))
        fn.emit(IndirectCallOp, [Int64Type], [index, ValueId(0), raw])[0]
      else:
        fn.emit(CallOp, [Int64Type], [ValueId(0), raw], target = 2)[0]
    else:
      if variant != "small":
        discard fn.emit(StoreOp, [], [other, input])
        fn.instructions[^1].offset = 17
      fn.emit(CallOp, [Int64Type], [ValueId(0), other], target = 2)[0]
  let sum = fn.emit(AddOp, [Int64Type], [first, second])[0]
  m.functions[1] = fn
  m.storeResult(sum)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x20\x02\x29\x00\x11" in code) == (variant == "slots")
  if variant != "small": # Do not execute an out-of-slot read.
    discard m.execute(if variant in ["raw", "indirect"]: 107 else: 150)

block:
  # The store has its own displacement. Combine it with the field
  # offset, including wrapping, before checking the caller's slot.
  var m = moduleForTest()
  var callee = function(@[AddressType, AddressType], @[], directOnly = true)
  let
    delta = callee.constant(Int64Type, uint64.high - 3)
    field = callee.emit(OffsetAddressOp, [AddressType], [ValueId(1), delta])[0]
    input = callee.constant(Int64Type, 42)
  discard callee.emit(StoreOp, [], [field, input])
  callee.instructions[^1].offset = 20
  callee.instructions[^1].volatile = true
  let x = callee.emit(LoadOp, [Int64Type], [ValueId(1)])[0]
  callee.instructions[^1].offset = 16
  discard callee.emit(StoreOp, [], [ValueId(1), x])
  callee.instructions[^1].offset = 8
  callee.finish()
  m.functions.add(callee)
  var fn = m.functions[1]
  fn.slots.add(IrSlot(byteCount: 24, alignment: 8))
  let slot = fn.emit(SlotAddressOp, [AddressType], [])[0]
  discard fn.emit(CallOp, [], [ValueId(0), slot], target = 2)
  let y = fn.emit(LoadOp, [Int64Type], [slot])[0]
  fn.instructions[^1].offset = 8
  m.functions[1] = fn
  m.storeResult(y)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x37\x00\x10" in code and "\x29\x00\x10" in code and "\x37\x00\x08" in code
  discard m.execute(42)

for shared in [false, true]:
  # An intervening store normally forces the field address into a local.
  # Read the parameter at the load itself unless the address is shared.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    base = ValueId(3)
    delta = fn.constant(Int64Type, 144)
    field = fn.emit(OffsetAddressOp, [AddressType], [base, delta])[0]
    input = fn.constant(Int64Type, 71)
  discard fn.emit(StoreOp, [], [base, input])
  fn.instructions[^1].offset = 144
  fn.instructions[^1].volatile = true
  let x = fn.emit(LoadOp, [Int64Type], [field])[0]
  if shared:
    discard fn.emit(StoreOp, [], [field, delta])
    fn.instructions[^1].volatile = true
  m.functions[1] = fn
  m.storeResult(x)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x20\x04\x42\x90\x01\x7c\x29\x00\x00" in code) == not shared
  discard m.execute(71)

for count in [2, 4]:
  # Keep an independent pair of address calculations ahead of both
  # loads. A larger group should no longer need one local per field.
  var m = moduleForTest()
  var fn = m.functions[1]
  let base = ValueId(3)
  for i in 1 .. count:
    let value = fn.constant(Int64Type, uint64(i))
    discard fn.emit(StoreOp, [], [base, value])
    fn.instructions[^1].offset = 8 * i
  var fields: seq[ValueId]
  for i in 1 .. count:
    let offset = fn.constant(Int64Type, uint64(8 * i))
    fields.add(fn.emit(OffsetAddressOp, [AddressType], [base, offset])[0])
  var total = fn.emit(LoadOp, [Int64Type], [fields[0]])[0]
  for i in 1 ..< count:
    let x = fn.emit(LoadOp, [Int64Type], [fields[i]])[0]
    total = fn.emit(AddOp, [Int64Type], [total, x])[0]
  m.functions[1] = fn
  m.storeResult(total)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  for i in 1 .. count:
    let load = "\x20\x04\x42" & char(8 * i) & "\x7c\x29\x00\x00"
    doAssert (load in code) == (count == 4)
  discard m.execute(count * (count + 1) div 2)

block:
  # Prepare the parameter field below a shared expression. Its address
  # wraps to 16 even when the caller passes the largest possible pointer.
  var m = moduleForTest()
  var callee = function(@[AddressType, AddressType], @[Int64Type])
  let
    delta = callee.constant(Int64Type, 17)
    field = callee.emit(OffsetAddressOp, [AddressType], [ValueId(1), delta])[0]
    input = callee.constant(Int64Type, 3)
  discard callee.emit(StoreOp, [], [ValueId(0), input])
  callee.instructions[^1].offset = 64
  let
    x = callee.emit(LoadOp, [Int64Type], [ValueId(0)])[0]
    sum = callee.emit(AddOp, [Int64Type], [x, input])[0]
  discard callee.emit(StoreOp, [], [field, sum])
  callee.instructions[^1].volatile = true
  let
    y = callee.emit(LoadOp, [Int64Type], [ValueId(0)])[0]
    total = callee.emit(AddOp, [Int64Type], [sum, y])[0]
  discard callee.emit(StoreOp, [], [ValueId(0), x])
  callee.finish([total])
  m.functions.add(callee)
  var fn = m.functions[1]
  let
    pointer = fn.constant(AddressType, uint64.high)
    value = fn.emit(CallOp, [Int64Type], [ValueId(0), pointer], target = 2)[0]
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x20\x02\x42\x11\x7c" in code
  doAssert "\x7c\x22" in code
  discard m.execute(70)

block:
  # Only the first read can consume the copy left by local.tee.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    x = fn.constant(Int64Type, 6)
    plus = fn.emit(AddOp, [Int64Type], [x, x])[0]
    square = fn.emit(MultiplyOp, [Int64Type], [plus, plus])[0]
  m.functions[1] = fn
  m.storeResult(square)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x7c\x22\x05\x20\x05\x7e" in code
  discard m.execute(144)

for (base, offset, prepared) in [
    (ValueId(0), 144, true), (ValueId(3), 0, true),
    (ValueId(3), 24, false), (ValueId(3), -24, false)]:
  # Store the sum immediately and use it again after a volatile read.
  # A raw pointer with a displacement must keep its wrapping addition.
  var m = moduleForTest()
  var fn = m.functions[1]
  let a = fn.constant(Int64Type, 5)
  discard fn.emit(StoreOp, [], [base, a])
  fn.instructions[^1].offset = offset
  let x = fn.emit(LoadOp, [Int64Type], [base])[0]
  fn.instructions[^1].offset = offset
  fn.instructions[^1].volatile = true
  let sum = fn.emit(AddOp, [Int64Type], [x, a])[0]
  discard fn.emit(StoreOp, [], [base, sum])
  fn.instructions[^1].offset = offset
  fn.instructions[^1].volatile = true
  let y = fn.emit(LoadOp, [Int64Type], [base])[0]
  fn.instructions[^1].offset = offset
  fn.instructions[^1].volatile = true
  let total = fn.emit(AddOp, [Int64Type], [sum, y])[0]
  m.functions[1] = fn
  m.storeResult(total)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x7c\x22\x05\x37" in code) == prepared
  discard m.execute(20)

block:
  # The destination itself must exist before it can be read.
  var m = moduleForTest()
  var fn = m.functions[1]
  let p = fn.emit(GlobalAddressOp, [AddressType], [])[0]
  discard fn.emit(StoreOp, [], [p, p])
  let bits = fn.emit(LoadOp, [Int64Type], [p])[0]
  m.functions[1] = fn
  m.storeResult(bits)
  discard m.execute(32)

block:
  # The destination precedes the entire expression, including both
  # volatile loads. The large displacement stays on the final store.
  var m = moduleForTest()
  var fn = m.functions[1]
  let ctx = ValueId(0)
  for i, number in [5'u64, 9'u64]:
    let initial = fn.constant(Int64Type, number)
    discard fn.emit(StoreOp, [], [ctx, initial])
    fn.instructions[^1].offset = 128 + i * 8
  let a = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 128
  fn.instructions[^1].volatile = true
  let b = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 136
  fn.instructions[^1].volatile = true
  let
    total = fn.emit(AddOp, [Int64Type], [a, b])[0]
    scale = fn.constant(Int64Type, 3)
    product = fn.emit(MultiplyOp, [Int64Type], [total, scale])[0]
  discard fn.emit(StoreOp, [], [ctx, product])
  fn.instructions[^1].offset = 144
  fn.instructions[^1].volatile = true
  let value = fn.emit(LoadOp, [Int64Type], [ctx])[0]
  fn.instructions[^1].offset = 144
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x20\x01\x20\x01\x29\x00\x80\x01\x20\x01\x29\x00\x88\x01" &
    "\x7c\x42\x03\x7e\x37\x00\x90\x01") in code
  discard m.execute(42)

for delta in [0, 8]:
  # The arena parameter is stable through a bitcast and a cancelling
  # offset. Keep a real addition when the net displacement is nonzero.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    arena = ValueId(3)
    increment = fn.constant(Int64Type, 9)
    ptrValue = fn.emit(OffsetAddressOp, [AddressType], [arena, increment])[0]
  fn.instructions[^1].offset = delta - 9
  let
    base = fn.emit(ConvertOp, [AddressType], [ptrValue])[0]
    initial = fn.constant(Int64Type, 7)
  discard fn.emit(StoreOp, [], [base, initial])
  let
    left = fn.emit(LoadOp, [Int64Type], [base])[0]
    square = fn.emit(MultiplyOp, [Int64Type], [left, left])[0]
  discard fn.emit(StoreOp, [], [base, square])
  let value = fn.emit(LoadOp, [Int64Type], [arena])[0]
  fn.instructions[^1].offset = delta
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x20\x04\x42\x07\x37\x00\x00\x20\x04\x29" in code) == (delta == 0)
  discard m.execute(49)

block:
  # A stack slot behind padding and an address bitcast needs just one
  # frame read per access. Both memory immediates include the field offset.
  var m = moduleForTest()
  var fn = m.functions[1]
  fn.slots.add(IrSlot(byteCount: 128, alignment: 8))
  fn.slots.add(IrSlot(byteCount: 16, alignment: 8))
  let
    slot = fn.emit(SlotAddressOp, [AddressType], [], target = 1)[0]
    base = fn.emit(ConvertOp, [AddressType], [slot])[0]
    number = fn.constant(Int64Type, 73)
  discard fn.emit(StoreOp, [], [base, number])
  fn.instructions[^1].offset = 3
  let value = fn.emit(LoadOp, [Int64Type], [base])[0]
  fn.instructions[^1].offset = 3
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x37\x00\x83\x01" in code and "\x29\x00\x83\x01" in code
  discard m.execute(73)

for variant in ["record", "field", "output", "indexed", "twice", "wrap"]:
  # A nested field lives at frame + 128 + 16 + 8. The callee checks
  # the passed pointer independently of the caller's field loads.
  var m = moduleForTest()
  m.storageTypes = @[
    IrStorage(kind: ScalarStorage, scalar: Int64Type, byteCount: 8, alignment: 8),
    IrStorage(name: "Pair", kind: StructStorage, byteCount: 16, alignment: 8,
      fields: Span(count: 2)),
    IrStorage(name: "Record", kind: StructStorage, byteCount: 32, alignment: 8,
      fields: Span(first: 2, count: 2))]
  m.fields = @[
    IrField(name: "a", storage: 1), IrField(name: "b", storage: 1, offset: 8),
    IrField(name: "x", storage: 2), IrField(name: "y", storage: 2, offset: 16)]
  var callee = function(@[AddressType, AddressType], @[Int64Type])
  let read = callee.emit(LoadOp, [Int64Type], [ValueId(1)])[0]
  if variant notin ["field", "output"]:
    callee.instructions[^1].offset = 24
  callee.finish([read])
  m.functions.add(callee)
  var fn = m.functions[1]
  fn.slots.add(IrSlot(byteCount: 128, alignment: 8))
  fn.slots.add(IrSlot(byteCount: 32, alignment: 8, storage: 3))
  let
    slot = fn.emit(SlotAddressOp, [AddressType], [], target = 1)[0]
    pair = fn.emit(FieldAddressOp, [AddressType], [slot], target = 3)[0]
    field = fn.emit(FieldAddressOp, [AddressType], [pair], target = 1)[0]
  if variant == "wrap":
    # The two displacements cancel, but the intermediate pointer is
    # outside the slot and requires wrapping arithmetic.
    fn.instructions[^2].offset = int64.high
    fn.instructions[^1].offset = -int64.high
  fn.values[int32(slot)].storage = 3
  fn.values[int32(pair)].storage = 2
  fn.values[int32(field)].storage = 1
  let
    a = fn.constant(Int64Type, 0x01020304)
    b = fn.constant(Int64Type, 5)
    sum = fn.emit(AddOp, [Int64Type], [a, b])[0]
  discard fn.emit(StoreOp, [], [field, sum])
  var raw = fn.emit(ConvertOp, [AddressType], [field])[0]
  if variant == "indexed":
    let index = fn.constant(UInt64Type, 0)
    raw = fn.emit(OffsetAddressOp, [AddressType], [raw, index])[0]
  let zero = fn.constant(UInt8Type, 0)
  for i in 1 .. 2:
    discard fn.emit(StoreOp, [], [raw, zero])
    fn.instructions[^1].offset = i
  if variant == "twice":
    discard fn.emit(CallOp, [Int64Type], [ValueId(0), slot], target = 2)
  let
    address = if variant in ["field", "output"]: field else: slot
    loaded = fn.emit(LoadOp, [Int64Type], [field])[0]
    called = fn.emit(CallOp, [Int64Type], [ValueId(0), address], target = 2)[0]
    checked = if variant == "output": fn.emit(LoadOp, [Int64Type], [field])[0] else: loaded
    combined = fn.emit(AddOp, [Int64Type], [called, checked])[0]
  m.functions[1] = fn
  m.storeResult(combined)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[2]
  for pattern in ["\x7c\x37\x00\x98\x01", "\x3d\x00\x99\x01", "\x29\x00\x98\x01"]:
    doAssert (pattern in code) == (variant in ["record", "field"])
  discard m.execute(2 * 0x01000009)

for variant in ["clear", "gap", "volatile", "nonzero", "indexed"]:
  # Only the contiguous zero run can become one i64.store32. Leave the
  # surrounding bytes untouched, even for unaligned mixed-width stores.
  var m = moduleForTest()
  var fn = m.functions[1]
  fn.slots.add(IrSlot(byteCount: 8, alignment: 8))
  let
    base = fn.emit(SlotAddressOp, [AddressType], [])[0]
    sentinel = fn.constant(UInt64Type, uint64.high)
    small = fn.constant(UInt8Type, 0)
    word = fn.constant(UInt16Type, uint64(variant == "nonzero"))
  discard fn.emit(StoreOp, [], [base, sentinel])
  discard fn.emit(StoreOp, [], [base, small])
  fn.instructions[^1].offset = 1
  discard fn.emit(StoreOp, [], [base, word])
  fn.instructions[^1].offset = 2
  fn.instructions[^1].volatile = variant == "volatile"
  discard fn.emit(StoreOp, [], [base, small])
  fn.instructions[^1].offset = if variant == "gap": 5 else: 4
  var source = base
  if variant == "indexed":
    # A second, indexed address of the same slot keeps it materialized.
    let
      alias = fn.emit(SlotAddressOp, [AddressType], [])[0]
      index = fn.constant(UInt64Type, 0)
    source = fn.emit(OffsetAddressOp, [AddressType], [alias, index])[0]
  let value = fn.emit(LoadOp, [Int64Type], [source])[0]
  m.functions[1] = fn
  m.storeResult(value)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert ("\x3e\x00\x01" in code) == (variant == "clear")
  let expected = case variant
    of "gap": 0xffff00ff000000ff'u64
    of "nonzero": 0xffffff00000100ff'u64
    else: 0xffffff00000000ff'u64
  discard m.execute(cast[int64](expected))
  if variant == "clear":
    # Check the selector alone for shared memory and a run which would
    # exceed its slot. Neither is a private, in-bounds clear.
    var shared = runtime
    shared.sharedMemory = true
    shared.stackLimitGlobal = 0
    doAssert "\x3e\x00\x01" notin emitWasmIr(m, shared, 1, @[]).bodies[^1]
    m.functions[1].slots[0].byteCount = 4
    doAssert "\x3e\x00\x01" notin emitWasmIr(m, runtime, 1, @[]).bodies[^1]

# A single memory access must preserve the declared signedness. A bool
# stored as a noncanonical byte still needs its low bit extracted.
for (kind, expected) in [(Int8Type, -2'i64), (Int16Type, -2'i64),
    (Int32Type, -2'i64), (UInt8Type, 254'i64), (UInt16Type, 65534'i64),
    (UInt32Type, 4294967294'i64), (BoolType, 0'i64)]:
  var load = moduleForTest()
  load.functions[1].slots.add(IrSlot(byteCount: 8, alignment: 8))
  let
    address = load.functions[1].emit(SlotAddressOp, [AddressType], [])[0]
    bits = load.functions[1].constant(UInt64Type, uint64.high - 1)
  discard load.functions[1].emit(StoreOp, [], [address, bits])
  let
    value = load.functions[1].emit(LoadOp, [kind], [address])[0]
    extended = load.functions[1].emit(ConvertOp, [Int64Type], [value],
      conversion = if expected < 0: SignExtendConversion else: ZeroExtendConversion)[0]
  load.storeResult(extended)
  discard load.execute(expected)

var bundle = moduleForTest()
var callee = function(@[AddressType], @[Float64Type, Float64Type], true)
let
  left = callee.constant(Float64Type, cast[uint64](1.75))
  right = callee.constant(Float64Type, cast[uint64](2.5))
callee.finish([left, right])
bundle.functions.add(callee)
let
  returned = bundle.functions[1].emit(CallOp, [Float64Type, Float64Type],
    [ValueId(0)], target = 2)
  sum = bundle.functions[1].emit(AddOp, [Float64Type], returned)[0]
  rounded = bundle.functions[1].emit(RoundOp, [Float64Type], [sum])[0]
  integer = bundle.functions[1].emit(ConvertOp, [Int64Type], [rounded],
    conversion = FloatIntegerConversion)[0]
bundle.storeResult(integer)
discard bundle.execute(4)

var host = moduleForTest()
host.hosts.add(IrHost(name: "test_host", failureMode: NoFailCall,
  signature: IrSignature(parameters: @[Int64Type, Float32Type],
    returns: @[Float32Type])))
let
  ignored = host.functions[1].constant(Int64Type, 999)
  floating = host.functions[1].constant(Float32Type,
    cast[uint32](6.5'f).uint64)
  returnedHost = host.functions[1].emit(HostCallOp, [Float32Type],
    [ignored, floating])[0]
  flooredHost = host.functions[1].emit(FloorOp, [Float32Type],
    [returnedHost])[0]
  hostInteger = host.functions[1].emit(ConvertOp, [Int64Type], [flooredHost],
    conversion = FloatIntegerConversion)[0]
host.storeResult(hostInteger)
discard host.execute(6, @["test_host"])
var rejected = false
try:
  discard emitWasmIr(host, runtime, 1, @["nifty_dispatch"])
except BackendError:
  rejected = true
doAssert rejected

proc checkContainer(kind: WasmContainerKind, length, capacity, expected: int,
    binding = 0) =
  ## Encode length, argument, second slot and output as base-100 digits.
  ## Test the last word of a multiword owner at a nonzero index.
  var module = moduleForTest()
  module.hosts.add(IrHost(name: "container", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType, Int64Type,
      AddressType, AddressType, AddressType])))
  var fn = module.functions[1]
  proc storage(bytes: int32): ValueId =
    let index = fn.slots.len
    fn.slots.add(IrSlot(byteCount: bytes, alignment: 8))
    result = fn.emit(SlotAddressOp, [AddressType], [], target = index)[0]
    discard fn.emit(ClearBytesOp, [], [result], byteCount = bytes)
  proc store(base: ValueId, offset: int, value: ValueId) =
    discard fn.emit(StoreOp, [], [base, value])
    fn.instructions[^1].offset = offset
  let
    receiver = storage(24)
    data = storage(48)
    args = storage(24)
    output = storage(24)
    id = fn.constant(Int64Type, uint64(binding))
  store(receiver, 0, fn.constant(Int64Type, uint64(length)))
  store(receiver, 8, fn.constant(Int64Type, uint64(capacity)))
  store(receiver, 16, data)
  store(data, 40, fn.constant(Int64Type, 23))
  store(args, 16, fn.constant(Int64Type, 17))
  discard fn.emit(HostCallOp, [], [ValueId(0), id, receiver, args, output])
  var resultValue = fn.emit(LoadOp, [Int64Type], [receiver])[0]
  let radix = fn.constant(Int64Type, 100)
  for (base, offset) in [(args, 16), (data, 40),
      (output, if kind == PopOwned: 16 else: 0)]:
    let digit = fn.emit(LoadOp, [Int64Type], [base])[0]
    fn.instructions[^1].offset = offset
    let shifted = fn.emit(MultiplyOp, [Int64Type], [resultValue, radix])[0]
    resultValue = fn.emit(AddOp, [Int64Type], [shifted, digit])[0]
  module.functions[1] = fn
  module.storeResult(resultValue)
  discard module.execute(expected, @["nifty_dispatch"],
    @[WasmContainer(kind: kind, elementBytes: 24)])

checkContainer(MoveOwned, 1, 2, 2_00_17_01)
checkContainer(PopOwned, 2, 2, 1_17_00_23)
checkContainer(ClearLength, 2, 2, 0_17_23_00)
checkContainer(MoveOwned, 2, 2, 2_17_23_99) # Growth must dispatch.
checkContainer(MoveOwned, 1, 2, 1_17_23_99, binding = 1)
checkContainer(DispatchContainer, 1, 2, 1_17_23_99)

var bulk = moduleForTest()
bulk.functions[1].slots.add(IrSlot(byteCount: 16, alignment: 8))
let slot = bulk.functions[1].emit(SlotAddressOp, [AddressType], [])[0]
discard bulk.functions[1].emit(ClearBytesOp, [], [slot], byteCount = 16)
let stored = bulk.functions[1].constant(UInt64Type, 0x1122)
discard bulk.functions[1].emit(StoreOp, [], [slot, stored])
let
  displacement = bulk.functions[1].constant(UInt64Type, 1)
  destination = bulk.functions[1].emit(OffsetAddressOp, [AddressType],
    [slot, displacement])[0]
discard bulk.functions[1].emit(MoveBytesOp, [], [destination, slot],
  byteCount = 7)
let moved = bulk.functions[1].emit(LoadOp, [UInt64Type], [destination])[0]
bulk.storeResult(moved)
discard bulk.execute(0x1122)

var vector = moduleForTest()
let
  laneOne = vector.functions[1].constant(Float32Type,
    cast[uint32](1.5'f).uint64)
  laneTwo = vector.functions[1].constant(Float32Type,
    cast[uint32](2.5'f).uint64)
  packed = vector.functions[1].emit(PackOp, [Float32x2Type],
    [laneOne, laneTwo])[0]
  doubled = vector.functions[1].emit(VectorAddOp, [Float32x2Type],
    [packed, packed])[0]
  reduced = vector.functions[1].emit(VectorSumOp, [Float32Type], [doubled])[0]
  vectorInteger = vector.functions[1].emit(ConvertOp, [Int64Type], [reduced],
    conversion = FloatIntegerConversion)[0]
vector.storeResult(vectorInteger)
discard vector.execute(8)

var indirect = moduleForTest()
var target = function(@[AddressType], @[Int64Type])
let targetResult = target.constant(Int64Type, 77)
target.finish([targetResult])
indirect.functions.add(target)
indirect.signatures.add(target.signature)
let
  tableIndex = indirect.functions[1].constant(AddressType,
    uint64(runtime.tableSize + 2))
  indirectResult = indirect.functions[1].emit(IndirectCallOp, [Int64Type],
    [tableIndex, ValueId(0)])[0]
indirect.storeResult(indirectResult)
discard indirect.execute(77)

proc arguments(fn: var IrFunction, values: openArray[ValueId]): Span =
  result = Span(first: int32(fn.operands.len), count: int32(values.len))
  fn.operands.add(values)

proc edge(fn: var IrFunction, target: int, values: openArray[ValueId]) =
  let span = fn.arguments(values)
  fn.edges.add(IrEdge(target: BlockId(target), arguments: span))

proc parameters(fn: var IrFunction, count: int): seq[ValueId] =
  fn.blocks.add(IrBlock(instructions: Span(first: int32(fn.instructions.len)),
    parameters: Span(first: int32(fn.values.len), count: int32(count))))
  for i in 0 ..< count:
    result.add(ValueId(fn.values.len))
    fn.values.add(IrValue(valueType: Int64Type))

block:
  # The single-use sum is the right operand. Keep it on the stack, then
  # push 3 and reverse the relation. A stored Boolean still needs i64.
  for kind in [Int64Type, UInt64Type]:
    for predicate in IrComparison:
      var m = moduleForTest()
      var fn = m.functions[1]
      let
        left = fn.constant(kind, 3)
        a = fn.constant(kind, uint64.high - 1)
        b = fn.constant(kind, 1)
        right = fn.emit(AddOp, [kind], [a, b])[0]
        test = fn.emit(CompareOp, [BoolType], [left, right])[0]
      fn.instructions[^1].comparison = predicate
      let value = fn.emit(ConvertOp, [Int64Type], [test], conversion = ZeroExtendConversion)[0]
      m.functions[1] = fn
      m.storeResult(value)
      let
        code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
        u = ord(kind == UInt64Type)
        opcode = [0x51, 0x52, 0x55 + u, 0x59 + u, 0x53 + u, 0x57 + u][ord(predicate)]
        less = kind == UInt64Type # 3 < uint64.high, but 3 > -1.
      doAssert "\x7c\x42\x03" & char(opcode) & "\xad" in code
      discard m.execute(int64([false, true, less, less, not less, not less][ord(predicate)]))

block:
  # Keep a larger literal in its defining block if either use escapes.
  for bothAfter in [false, true]:
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      x = fn.constant(Int64Type, 65536)
      one = fn.constant(Int64Type, 1)
      a = if bothAfter: x else: fn.emit(AddOp, [Int64Type], [x, one])[0]
    fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator, edges: Span(count: 1))
    fn.edge(1, [])
    discard fn.parameters(0)
    let total = fn.emit(AddOp, [Int64Type], [a, x])[0]
    m.functions[1] = fn
    m.storeResult(total)
    var encoded = ""
    encoded.constant(65536)
    doAssert emitWasmIr(m, runtime, 1, @[]).bodies[^1].count(encoded) == 1
    discard m.execute(if bothAfter: 131072 else: 131073)

block:
  # Only an adjacent, single-use comparison with available inputs can
  # consume its choices and predicate in WASM select order.
  for computed in ["none", "left", "right", "both"]:
    for shared in [false, true]:
      for x in [2'u64, 9'u64]:
        var m = moduleForTest()
        var fn = m.functions[1]
        let
          a = fn.constant(Int64Type, x)
          b = fn.constant(Int64Type, 6)
          zero = fn.constant(Int64Type, 0)
          stacked = computed in ["left", "both"]
          left = if stacked: fn.emit(AddOp, [Int64Type], [a, a])[0] else: a
          right = if computed in ["right", "both"]:
              fn.emit(AddOp, [Int64Type], [b, zero])[0]
            else: b
          test = fn.emit(CompareOp, [BoolType], [left, right])[0]
        fn.instructions[^1].comparison = LessComparison
        let pick = fn.emit(SelectOp, [Int64Type], [test, a, b])[0]
        let output = if shared:
            fn.emit(SelectOp, [Int64Type], [test, pick, b])[0]
          else: pick
        m.functions[1] = fn
        m.storeResult(output)
        let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
        doAssert ("\x53\x1b" in code) == (not stacked and not shared)
        doAssert ("\x50\x1b" in code) == (stacked or shared)
        discard m.execute(if x == 2: 2 else: 6)

block:
  # Unordered predicates keep their original comparison. Select a SIMD
  # value so the result still needs the typed form of select.
  var m = moduleForTest()
  var fn = m.functions[1]
  let
    nan = fn.constant(Float64Type, 0x7ff8000000000000'u64)
    zero = fn.constant(Float64Type, 0)
    yes = fn.constant(Float32x2Type, 0)
    no = fn.constant(Float32x2Type, 0x4080000040400000'u64)
    test = fn.emit(CompareOp, [BoolType], [nan, zero])[0]
  fn.instructions[^1].comparison = LessComparison
  let
    pair = fn.emit(SelectOp, [Float32x2Type], [test, yes, no])[0]
    sum = fn.emit(VectorSumOp, [Float32Type], [pair])[0]
    resultValue = fn.emit(ConvertOp, [Int64Type], [sum], conversion = FloatIntegerConversion)[0]
  m.functions[1] = fn
  m.storeResult(resultValue)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x63\x1c\x01\x7b" in code
  discard m.execute(7)

for path in 0 .. 2:
  # A nested br_if and an unconditional jump can both exit directly.
  # The other arm reaches a nonempty block before falling off the end.
  var m = moduleForTest()
  var fn = m.functions[1]
  for i in 0 .. 1:
    let test = fn.constant(BoolType, uint64(path == i))
    fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([test]), edges: Span(first: int32(2 * i), count: 2))
    fn.edge(3 + i, [])
    fn.edge(i + 1, [])
    discard fn.parameters(0)
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 4, count: 1))
  fn.edge(4, [])
  discard fn.parameters(0)
  let
    address = fn.emit(GlobalAddressOp, [AddressType], [])[0]
    value = fn.constant(Int64Type, 73)
  discard fn.emit(StoreOp, [], [address, value])
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 5, count: 1))
  fn.edge(4, [])
  discard fn.parameters(0)
  fn.finish()
  m.functions[1] = fn
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x0d\x01\x0f\x0b" in code
  doAssert code.endsWith("\x37\x00\x00\x0b")
  discard m.execute(if path == 0: 73 else: 0)

block:
  # Short-circuit either arm. A skipped right-hand side must never run.
  for taken in [false, true]:
    for input in [false, true]:
      var m = moduleForTest()
      var fn = m.functions[1]
      let test = fn.constant(BoolType, uint64(input))
      fn.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
        arguments: fn.arguments([test]), edges: Span(count: 2))
      for arm in [true, false]:
        if arm == taken: fn.edge(2, [test])
        else: fn.edge(1, [])
      discard fn.parameters(0)
      if taken == input:
        fn.blocks[^1].terminator.kind = UnreachableTerminator
      else:
        let other = fn.constant(BoolType, uint64(taken))
        fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
          edges: Span(first: 2, count: 1))
        fn.edge(2, [other])
      let arg = fn.parameters(1)[0]
      fn.values[int32(arg)].valueType = BoolType
      let value = fn.emit(ConvertOp, [Int64Type], [arg], conversion = ZeroExtendConversion)[0]
      m.functions[1] = fn
      m.storeResult(value)
      let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
      let pattern = if taken: "\x22\x05\xa7\x0d" else: "\x22\x05\xa7\x45\x0d"
      doAssert pattern in code
      discard m.execute(int64(taken))

block:
  # A value-producing chain with mixed operators should keep all three
  # comparisons as i32 until the final join. Extra incoming edges and
  # potentially trapping right-hand sides must retain their branches.
  proc checkChain(bits: int, extra = "") =
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      zero = fn.constant(Int64Type, 0)
      one = fn.constant(Int64Type, 1)
      x = fn.constant(Int64Type, uint64(bits and 1))
      y = fn.constant(Int64Type, uint64((bits shr 1) and 1))
      z = fn.constant(Int64Type, uint64((bits shr 2) and 1))
    var test = fn.emit(CompareOp, [BoolType], [x, zero])[0]
    fn.instructions[^1].comparison = NotEqualComparison
    for i in 0 .. 1:
      let pos = int32(fn.edges.len)
      fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
        arguments: fn.arguments([test]), edges: Span(first: pos, count: 2))
      # (x != 0 and y != 0) or z == 1
      for arm in 0 .. 1:
        if arm == 1 - i:
          fn.edge(2 * i + 2, [test])
        else:
          fn.edge(2 * i + 1, [])
      discard fn.parameters(0)
      var value = if i == 0: y else: z
      if extra == "trap" and i == 0:
        value = fn.emit(DivideOp, [Int64Type], [value, x])[0]
      let limit = fn.constant(Int64Type, uint64(i))
      let right = fn.emit(CompareOp, [BoolType], [value, limit])[0]
      fn.instructions[^1].comparison = if i == 0: NotEqualComparison else: EqualComparison
      fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
        edges: Span(first: pos + 2, count: 1))
      fn.edge(2 * i + 2, [right])
      test = fn.parameters(1)[0]
      fn.values[int32(test)].valueType = BoolType
    let
      wide = fn.emit(ConvertOp, [Int64Type], [test], conversion = ZeroExtendConversion)[0]
      answer = fn.emit(AddOp, [Int64Type], [wide, one])[0]
    m.functions[1] = fn
    m.storeResult(answer)
    if extra == "edge":
      discard m.functions[1].parameters(0)
      let flag = m.functions[1].constant(BoolType, 1)
      m.functions[1].blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
        edges: Span(first: 6, count: 1))
      m.functions[1].edge(2, [flag])
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    doAssert ("\x72\xad" in code) == (extra == "")
    if extra == "":
      doAssert "\x71" in code and "\x0d" notin code
      doAssert code.count("\xad") == 1
    discard m.execute(1 + int64((bits and 3) == 3 or (bits and 4) != 0))

  for bits in 0 .. 7:
    checkChain(bits)
    checkChain(bits, "trap")
    checkChain(bits, "edge")

block:
  # A short-circuit edge can bypass a Boolean join used only by a branch.
  # The skipped side would trap. The evaluated side must perform its store.
  for short in [true, false]:
    for left in [true, false]:
      for right in [true, false]:
        for reuse in [false, true]:
          var m = moduleForTest()
          var fn = m.functions[1]
          let
            zero = fn.constant(Int64Type, 0)
            x = fn.constant(Int64Type, uint64(left))
            y = fn.constant(Int64Type, uint64(right))
            divisor = fn.constant(Int64Type, uint64(left != short))
            flag = fn.emit(GlobalAddressOp, [AddressType], [])[0]
          discard fn.emit(StoreOp, [], [flag, zero])
          let first = fn.emit(CompareOp, [BoolType], [x, zero])[0]
          fn.instructions[^1].comparison = NotEqualComparison
          fn.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
            arguments: fn.arguments([first]), edges: Span(count: 2))
          for arm in [true, false]:
            if arm == short: fn.edge(2, [first])
            else: fn.edge(1, [])
          discard fn.parameters(0)
          let quotient = fn.emit(DivideOp, [Int64Type], [y, divisor])[0]
          discard fn.emit(StoreOp, [], [flag, divisor])
          fn.instructions[^1].volatile = true
          let second = fn.emit(CompareOp, [BoolType], [quotient, zero])[0]
          fn.instructions[^1].comparison = NotEqualComparison
          fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
            edges: Span(first: 2, count: 1))
          fn.edge(2, [second])
          let joined = fn.parameters(1)[0]
          fn.values[int32(joined)].valueType = BoolType
          fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
            arguments: fn.arguments([joined]), edges: Span(first: 3, count: 2))
          fn.edge(3, [])
          fn.edge(4, [])
          m.functions[1] = fn
          for arm in [true, false]:
            discard m.functions[1].parameters(0)
            let
              seen = m.functions[1].emit(LoadOp, [Int64Type], [flag])[0]
              mark = m.functions[1].constant(Int64Type, if arm: 10 else: 20)
              value = m.functions[1].emit(AddOp, [Int64Type], [seen, mark])[0]
            if reuse:
              let
                saved = m.functions[1].emit(ConvertOp, [Int64Type], [joined],
                  conversion = ZeroExtendConversion)[0]
                sum = m.functions[1].emit(AddOp, [Int64Type], [value, saved])[0]
              m.storeResult(sum)
            else:
              m.storeResult(value)
          let
            code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
            take = if left == short: left else: right
          doAssert ("\xad\x22" in code) == reuse, code.toHex()
          discard m.execute((if take: 10 else: 20) + int64(left != short) + int64(reuse and take))

block:
  # The untaken back edge must leave its loop parameter intact for the exit.
  var m = moduleForTest()
  var fn = m.functions[1]
  let initial = fn.constant(BoolType, 1)
  fn.blocks[0].terminator = IrTerminator(kind: JumpTerminator, edges: Span(count: 1))
  fn.edge(1, [initial])
  let previous = fn.parameters(1)[0]
  fn.values[int32(previous)].valueType = BoolType
  let done = fn.constant(BoolType, 0)
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([done]), edges: Span(first: 1, count: 2))
  fn.edge(1, [done])
  fn.edge(2, [])
  discard fn.parameters(0)
  let value = fn.emit(ConvertOp, [Int64Type], [previous], conversion = ZeroExtendConversion)[0]
  m.functions[1] = fn
  m.storeResult(value)
  discard m.execute(1)

block:
  # Two single-use expressions with a literal between their destinations.
  # Pop the literal first, then the two expressions in reverse stack order.
  # Also exercise the fallback when the computed values are swapped.
  for swap in [false, true]:
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      a = fn.constant(Int64Type, 7)
      b = fn.constant(Int64Type, 3)
      sum = fn.emit(AddOp, [Int64Type], [a, b])[0]
      diff = fn.emit(SubtractOp, [Int64Type], [a, b])[0]
    fn.blocks[0].terminator = IrTerminator(kind: JumpTerminator, edges: Span(count: 1))
    fn.edge(1, if swap: [diff, b, sum] else: [sum, b, diff])
    let
      args = fn.parameters(3)
      product = fn.emit(MultiplyOp, [Int64Type], [args[0], args[1]])[0]
      answer = fn.emit(SubtractOp, [Int64Type], [product, args[2]])[0]
    m.functions[1] = fn
    m.storeResult(answer)
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    if not swap:
      doAssert "\x7c\x42\x07\x42\x03\x7d\x42\x03\x21\x06\x21\x07" in code
    discard m.execute(if swap: 2 else: 26)

block:
  # A computed result may stay below the rest of a return bundle.
  var m = moduleForTest()
  var pair = function(@[AddressType], @[Float64Type, Float64Type], true)
  let
    a = pair.constant(Float64Type, cast[uint64](9.0))
    b = pair.constant(Float64Type, cast[uint64](4.0))
    x = pair.emit(SubtractOp, [Float64Type], [a, b])[0]
    y = pair.constant(Float64Type, cast[uint64](4.0))
  pair.finish([x, y])
  m.functions.add(pair)
  let
    values = m.functions[1].emit(CallOp, [Float64Type, Float64Type], [ValueId(0)], target = 2)
    answer = m.functions[1].emit(SubtractOp, [Float64Type], values)[0]
    raw = m.functions[1].emit(ConvertOp, [Int64Type], [answer])[0]
  m.storeResult(raw)
  doAssert "\xa1\x44\0\0\0\0\0\0\x10\x40\x0f" in emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  discard m.execute(cast[int64](1.0))

block:
  # A fallthrough edge can forward its first local. The next local's index
  # crosses the one-byte LEB boundary, so patch only its opcode.
  var m = moduleForTest()
  var fn = m.functions[1]
  let x = fn.constant(Int64Type, 3)
  var inputs: array[123, ValueId]
  for v in inputs.mitems: v = x
  fn.blocks[0].terminator = IrTerminator(kind: JumpTerminator, edges: Span(count: 1))
  fn.edge(1, inputs)
  let
    args = fn.parameters(inputs.len)
    plus = fn.emit(AddOp, [Int64Type], [args[0], args[^1]])[0]
    square = fn.emit(MultiplyOp, [Int64Type], [plus, plus])[0]
  m.functions[1] = fn
  m.storeResult(square)
  let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
  doAssert "\x22\x05\x20\x7f\x7c\x22\x80\x01\x20\x80\x01\x7e" in code
  discard m.execute(36)

for shape in ["limit", "peak", "unrelated"]:
  # A shared load or sum is compared with a later volatile load. Keep
  # the value for the store on either exit. Never cross a separate read.
  for reverse in [false, true]:
    for kind in [Int64Type, UInt64Type]:
      var m = moduleForTest()
      var fn = m.functions[1]
      let
        ctx = ValueId(0)
        x = fn.constant(kind, uint64.high)
        y = fn.constant(kind, 3)
        dest = fn.emit(GlobalAddressOp, [AddressType], [])[0]
      discard fn.emit(StoreOp, [], [ctx, x])
      fn.instructions[^1].offset = 8
      discard fn.emit(StoreOp, [], [dest, y])
      let input = fn.emit(LoadOp, [kind], [ctx])[0]
      fn.instructions[^1].offset = 8
      fn.instructions[^1].volatile = true
      let shared = if shape == "peak":
          fn.emit(AddOp, [kind], [input, x])[0]
        else: input
      let ptrValue = if shape != "limit":
          fn.emit(LoadOp, [AddressType], [ctx])[0]
        else: dest
      let address = if shape == "unrelated": dest else: ptrValue
      let other = fn.emit(LoadOp, [kind], [address])[0]
      fn.instructions[^1].volatile = true
      let operands = if reverse: [other, shared] else: [shared, other]
      let test = fn.emit(CompareOp, [BoolType], operands)[0]
      fn.instructions[^1].comparison = LessComparison
      fn.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
        arguments: fn.arguments([test]), edges: Span(count: 2))
      fn.edge(1, [])
      fn.edge(2, [])
      for taken in [true, false]:
        discard fn.parameters(0)
        let value = if taken: shared else: fn.emit(AddOp, [kind], [shared, y])[0]
        discard fn.emit(StoreOp, [], [ptrValue, value])
        fn.finish()
      m.functions[1] = fn
      let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
      let op = (if reverse: 0x57 else: 0x59) + ord(kind == UInt64Type)
      doAssert ("\x29\x00\x00" & char(op) & "\x0d" in code) == (shape != "unrelated")
      let first = if shape == "peak": -2'i64 else: -1'i64
      let less = (kind == Int64Type) xor reverse
      discard m.execute(if less: first else: first + 3)

block:
  # Short-circuit OR and AND forward the first result or the upper test
  # to a Boolean join. Only the join's final branch needs a predicate.
  proc checkRange(x, lo, hi: int64, outside, strict: bool, extra = "") =
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      value = fn.constant(Int64Type, cast[uint64](x))
      low = fn.constant(Int64Type, cast[uint64](lo))
      first = fn.emit(CompareOp, [BoolType], [value, low])[0]
    fn.instructions[^1].comparison = if outside: LessComparison else: GreaterEqualComparison
    fn.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([first]), edges: Span(count: 2))
    if outside:
      fn.edge(2, [first])
      fn.edge(1, [])
    else:
      fn.edge(1, [])
      fn.edge(2, [first])
    discard fn.parameters(0)
    if extra == "volatile":
      discard fn.emit(LoadOp, [Int64Type], [ValueId(0)])
      fn.instructions[^1].volatile = true
    let
      high = fn.constant(Int64Type, cast[uint64](hi))
      second = fn.emit(CompareOp, [BoolType], [value, high])[0]
    fn.instructions[^1].comparison = if outside:
        (if strict: GreaterEqualComparison else: GreaterComparison)
      else:
        (if strict: LessComparison else: LessEqualComparison)
    fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
      edges: Span(first: 2, count: 1))
    fn.edge(2, [second])
    let joined = fn.parameters(1)[0]
    fn.values[int32(joined)].valueType = BoolType
    fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([joined]), edges: Span(first: 3, count: 2))
    fn.edge(3, [])
    fn.edge(4, [])
    m.functions[1] = fn
    for answer in [1'u64, 0]:
      discard m.functions[1].parameters(0)
      let v = m.functions[1].constant(Int64Type, answer)
      m.storeResult(v)
    if extra == "edge":
      # A third predecessor can supply a different Boolean.
      discard m.functions[1].parameters(0)
      let flag = m.functions[1].constant(BoolType, 0)
      m.functions[1].blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
        edges: Span(first: 5, count: 1))
      m.functions[1].edge(2, [flag])
    let
      code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
      inRange = x >= lo and (if strict: x < hi else: x <= hi)
      op = if outside: "\x58" else: "\x56" # true falls through
    doAssert (op & "\x0d" in code) == (extra.len == 0), code.toHex()
    discard m.execute(int64(inRange xor outside))

  for outside in [true, false]:
    for x in [-1'i64, 0, 262143, 262144, int64.low, int64.high]:
      checkRange(x, 0, 262143, outside, false)
    for x in [-4'i64, -3, 1, 2]:
      checkRange(x, -3, 2, outside, true)
    checkRange(int64.high, -3, int64.high, outside, false)
    checkRange(1, 0, 2, outside, false, "volatile")
    checkRange(1, 0, 2, outside, false, "edge")

block:
  # The true arm falls through. The false arm must branch when the original
  # predicate is false, including unordered floating-point comparisons.
  proc checkBranch(kind: IrType, predicate: IrComparison, a, b: uint64,
      expected: int64, pattern: string, computeRight = false) =
    var m = moduleForTest()
    var fn = m.functions[1]
    let
      x = fn.constant(kind, a)
      literal = fn.constant(kind, b)
      y = if computeRight: fn.emit(AddOp, [kind], [literal, literal])[0] else: literal
      test = fn.emit(CompareOp, [BoolType], [x, y])[0]
    fn.instructions[^1].comparison = predicate
    fn.blocks[0].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([test]), edges: Span(count: 2))
    fn.edge(1, [])
    fn.edge(2, [])
    m.functions[1] = fn
    for answer in [1'u64, 0]:
      discard m.functions[1].parameters(0)
      let value = m.functions[1].constant(Int64Type, answer)
      m.storeResult(value)
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    doAssert pattern & "\x0d" in code, code.toHex()
    discard m.execute(expected)

  checkBranch(Int64Type, EqualComparison, 0, 1'u64 shl 32, 0, "\x50\x45")
  checkBranch(Int64Type, NotEqualComparison, 1'u64 shl 32, 0, 1, "\x50")
  checkBranch(Int64Type, LessComparison, uint64.high, 2, 1, "\x59")
  checkBranch(UInt64Type, LessComparison, uint64.high, 2, 0, "\x5a")
  checkBranch(Int64Type, LessEqualComparison, 3, 3, 1, "\x55")
  checkBranch(Int64Type, GreaterComparison, 3, 3, 0, "\x57")
  checkBranch(Int64Type, GreaterEqualComparison, 3, 4, 0, "\x53")
  # Reverse the stacked comparison and complement it for the false arm.
  checkBranch(Int64Type, LessComparison, 3, 2, 1, "\x7c\x42\x03\x57", true)
  checkBranch(UInt64Type, GreaterComparison, 4, 2, 0, "\x7c\x42\x04\x5a", true)
  checkBranch(Float64Type, LessComparison, 0x7ff8000000000000'u64, 0, 0, "\x63\x45")
  checkBranch(Float32Type, GreaterEqualComparison, 0, 0x7fc00000'u64, 0, "\x60\x45")

block:
  # Preserve local indices around a change of type and across LEB128
  # boundaries in both the run length and the number of declarations.
  doAssert body("", []) == "\x02\x00\x0b"
  var locals: seq[int]
  for i in 0 ..< 128: locals.add(I64)
  locals.add([F32, F32, I64])
  doAssert body("\x01", locals) ==
    "\x0a\x03\x80\x01\x7e\x02\x7d\x01\x7e\x01\x0b"
  locals.setLen(0)
  for i in 0 ..< 128: locals.add(if i mod 2 == 0: I64 else: F64)
  var reader = WasmReader(bytes: body("", locals))
  doAssert reader.unsigned() == 259
  doAssert reader.unsigned() == 128
  for kind in locals:
    doAssert reader.unsigned() == 1
    doAssert reader.byte() == kind
  doAssert reader.byte() == 0x0b

block:
  proc localCount(module: IrModule): int =
    ## Count declared locals independently of how the encoder groups them.
    var reader = WasmReader(bytes: emitWasmIr(module, runtime, 1, @[]).bodies[^1])
    discard reader.unsigned() # Body size
    let groups = reader.unsigned()
    for i in 0 ..< groups:
      result += reader.unsigned()
      discard reader.byte()

  var empty = moduleForTest()
  empty.functions[1].finish()
  doAssert empty.localCount() == 0
  # The guard still traps on stack exhaustion, even with no slot or call.
  let leaf = emitWasmIr(empty, runtime, 1, @[]).bodies[^1]
  doAssert leaf.endsWith("\x54\x04\x40\x10\x02\x00\x0b\x0b")
  discard empty.execute(0)

  # A caller with no slots must still pass the reduced top to its callee.
  var caller = moduleForTest()
  var callee = function(@[AddressType], @[])
  callee.finish()
  caller.functions.add(callee)
  discard caller.functions[1].emit(CallOp, [], [ValueId(0)], target = 2)
  caller.functions[1].finish()
  let call = emitWasmIr(caller, runtime, 1, @[]).bodies[2]
  doAssert "\x20\x00\x42\x10\x7d\x21\x05\x20\x05\x20\x01\x10" in call
  discard caller.execute(0)

  # Block parameters have dedicated locals. Force the frame to index 127
  # and then 128, where using the dead stack parameter saves a byte per read.
  for count in [122, 123]:
    var m = moduleForTest()
    var fn = m.functions[1]
    var args: seq[ValueId]
    for i in 0 ..< count:
      args.add(fn.constant(Int64Type, uint64(i)))
    fn.blocks[0].terminator = IrTerminator(kind: JumpTerminator, edges: Span(count: 1))
    fn.edge(1, args)
    let values = fn.parameters(count)
    fn.slots.add(IrSlot(byteCount: 8, alignment: 8))
    let base = fn.emit(SlotAddressOp, [AddressType], [])[0]
    discard fn.emit(StoreOp, [], [base, values[^1]])
    let
      output = fn.emit(GlobalAddressOp, [AddressType], [])[0]
      value = fn.emit(LoadOp, [Int64Type], [base])[0]
    discard fn.emit(StoreOp, [], [output, value])
    fn.finish()
    m.functions[1] = fn
    let code = emitWasmIr(m, runtime, 1, @[]).bodies[^1]
    let frame = if count == 122: "\x7f" else: "\x00"
    doAssert "\x7d\x21" & frame in code
    doAssert "\x20" & frame & "\x29\x00\x00" in code
    discard m.execute(int64(count - 1))

  var module = moduleForTest()
  var fn = module.functions[1]
  let
    live = fn.constant(Int64Type, 9000)
    sent = fn.constant(Int64Type, 9001)
  # Both values also have a local use. One survives the jump directly,
  # the other is transferred as an edge argument after the calculation.
  discard fn.emit(AddOp, [Int64Type], [live, sent])
  var
    n = fn.constant(Int64Type, 3)
    x = fn.constant(Float64Type, cast[uint64](1.0))
  for i in 0 ..< 20:
    # Using each input twice forces a local instead of a stacked operand.
    n = fn.emit(AddOp, [Int64Type], [n, n])[0]
    x = fn.emit(AddOp, [Float64Type], [x, x])[0]
  let
    whole = fn.emit(ConvertOp, [Int64Type], [x], conversion = FloatIntegerConversion)[0]
    total = fn.emit(AddOp, [Int64Type], [n, whole])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(count: 1))
  fn.edge(1, [sent, total])
  let
    args = fn.parameters(2)
    subtotal = fn.emit(AddOp, [Int64Type], [live, args[0]])[0]
    answer = fn.emit(AddOp, [Int64Type], [subtotal, args[1]])[0]
  module.functions[1] = fn
  module.storeResult(answer)
  doAssert module.localCount() <= 10
  discard module.execute(9000 + 9001 + (4 shl 20))

proc loopModule(enterBody: bool): IrModule =
  ## Two paths into a counting loop. Entering the body directly forces
  ## dispatch, while jumping past the loop admits a structured exit.
  result = moduleForTest()
  var fn = result.functions[1]
  let
    a = fn.constant(Int64Type, 17)
    b = fn.constant(Int64Type, 29)
    zero = fn.constant(Int64Type, 0)
    one = fn.constant(Int64Type, 1)
    limit = fn.constant(Int64Type, 3)
    initial = fn.constant(BoolType, uint64(not enterBody))
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([initial]), edges: Span(first: 0, count: 2))
  fn.edge(1, [a, b, zero])
  if enterBody:
    fn.edge(2, [a, b, zero])
  else:
    fn.edge(4, [])
  let
    header = fn.parameters(3)
    more = fn.emit(CompareOp, [BoolType], [header[2], limit])[0]
  fn.instructions[^1].comparison = LessComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([more]), edges: Span(first: 2, count: 2))
  if enterBody:
    fn.edge(2, header)
  else:
    fn.edge(2, [])
  fn.edge(3, [header[1]])
  # The direct loop swaps two live locals on its back edge. With a second
  # entrance, the body needs its own parameters instead.
  var values = fn.parameters(if enterBody: 3 else: 0)
  if not enterBody:
    values = header
  let next = fn.emit(AddOp, [Int64Type], [values[2], one])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 4, count: 1))
  fn.edge(1, [values[1], values[0], next])
  let output = fn.parameters(1)[0]
  result.functions[1] = fn
  result.storeResult(output)
  if not enterBody:
    discard result.functions[1].parameters(0)
    result.functions[1].blocks[^1].terminator.kind = UnreachableTerminator

for enterBody in [false, true]:
  let
    module = loopModule(enterBody)
    code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  # The direct path opens a block around a loop. Only dispatch compares
  # its i32 program counter to the middle block (i32.const 2, i32.lt_u).
  doAssert "\x03\x40" in code
  doAssert ("\x02\x40" in code) == not enterBody
  doAssert ("\x45\x0d" in code) == not enterBody # i32.eqz, br_if
  doAssert ("\x41\x02\x49" in code) == enterBody
  discard module.execute(17)

block:
  # The header is still the only way into the loop, but the body precedes
  # it in storage. Reorder for WASM without changing the caller's IR.
  var module = loopModule(false)
  template fn: untyped = module.functions[1]
  swap(fn.blocks[1], fn.blocks[2])
  for edge in fn.edges.mitems:
    if int32(edge.target) in 1 .. 2:
      edge.target = BlockId(3 - int32(edge.target))
  let
    before = module.dumpFunction(1)
    code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  doAssert module.dumpFunction(1) == before
  doAssert "\x03\x40" in code
  doAssert "\x41\x02\x49" notin code
  discard module.execute(17)

proc checkCounters(count, initial, expected: int, helper = true,
    nearEnd = false, overlap = false, volatileRead = false, storeOffset = 0) =
  ## All input bytes start at zero. With overlap, writes to counters zero
  ## and one change the keys at offsets 1 and 9 before the loop reads them.
  var module = moduleForTest()
  var fn = module.functions[1]
  let
    top = runtime.memoryPages * 65536
    source = fn.constant(AddressType, uint64(top - count - 4096))
    table = fn.constant(AddressType, uint64(if nearEnd: top - 8
      elif overlap: top - count - 4095 else: top - 2048))
    zero = fn.constant(Int64Type, 0)
    one = fn.constant(Int64Type, 1)
    width = fn.constant(Int64Type, 8)
    limit = fn.constant(Int64Type, uint64(count))
    seed = fn.constant(Int64Type, uint64(initial))
  discard fn.emit(StoreOp, [], [table, seed])

  template jump(dest: int, args: untyped) =
    fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
      edges: Span(first: int32(fn.edges.len), count: 1))
    fn.edge(dest, args)
  template below(value: ValueId, yes, no: int) =
    let condition = fn.emit(CompareOp, [BoolType], [value, limit])[0]
    fn.instructions[^1].comparison = LessComparison
    fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([condition]),
      edges: Span(first: int32(fn.edges.len), count: 2))
    fn.edge(yes, [])
    fn.edge(no, [])

  jump(1, [zero])
  let index = fn.parameters(1)[0]
  below(index, 2, 5)
  discard fn.parameters(0)
  let
    address = fn.emit(OffsetAddressOp, [AddressType], [source, index])[0]
    key = fn.emit(LoadOp, [UInt8Type], [address])[0]
  fn.instructions[^1].volatile = volatileRead
  proc slot(): ValueId =
    let
      wide = fn.emit(ConvertOp, [Int64Type], [key],
        conversion = ZeroExtendConversion)[0]
      offset = fn.emit(MultiplyOp, [Int64Type], [wide, width])[0]
    fn.emit(OffsetAddressOp, [AddressType], [table, offset])[0]
  let
    read = slot()
    current = fn.emit(LoadOp, [Int64Type], [read])[0]
  below(current, 3, 4)
  discard fn.parameters(0)
  let
    write = slot()
    incremented = fn.emit(AddOp, [Int64Type], [current, one])[0]
  discard fn.emit(StoreOp, [], [write, incremented])
  fn.instructions[^1].offset = storeOffset
  jump(4, [])
  discard fn.parameters(0)
  let next = fn.emit(AddOp, [Int64Type], [index, one])[0]
  jump(1, [next])
  discard fn.parameters(0)
  let finalCount = fn.emit(LoadOp, [Int64Type], [table])[0]
  module.functions[1] = fn
  module.storeResult(finalCount)
  let image = emitWasmIr(module, runtime, 1, @[])
  doAssert image.bodies.len == module.functions.len + 1 + int(helper)
  let binary = module.execute(expected)
  # The private helper follows the IR bodies but stays out of the table.
  var reader = WasmReader(bytes: binary, position: 8)
  while reader.byte() != 4:
    discard reader.name()
  var section = WasmReader(bytes: reader.name())
  doAssert section.unsigned() == 1
  doAssert section.byte() == 0x70
  doAssert section.unsigned() == runtime.tableFlags
  doAssert section.unsigned() == runtime.tableSize + module.functions.len

checkCounters(4095, 0, 4095, helper = false)
checkCounters(4096, 0, 4096)
checkCounters(8199, 7, 8199)   # Exact headroom for two blocks, saturated tail.
checkCounters(8199, 8, 8199)   # Fall back before the first update.
checkCounters(4096, 5000, 5000)
checkCounters(4096, 0, 4096, nearEnd = true) # Only the first slot is readable.
checkCounters(4096, 0, 4094, overlap = true)
checkCounters(4096, 0, 4096, helper = false, volatileRead = true)
checkCounters(4096, 0, 0, helper = false, storeOffset = 8)

proc guardedModule(start, limit, step: int64, isVolatile: bool): IrModule =
  ## Increment one memory counter only on even iterations. Each update must
  ## see the previous one, including transitions between groups and the tail.
  result = moduleForTest()
  var fn = result.functions[1]
  fn.slots.add(IrSlot(byteCount: 8, alignment: 8))
  let
    addrCount = fn.emit(SlotAddressOp, [AddressType], [])[0]
    zero = fn.constant(Int64Type, 0)
    one = fn.constant(Int64Type, 1)
    first = fn.constant(Int64Type, cast[uint64](start))
    stop = fn.constant(Int64Type, uint64(limit))
    stride = fn.constant(Int64Type, uint64(step))
  discard fn.emit(StoreOp, [], [addrCount, zero])
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 0, count: 1))
  fn.edge(1, [first])
  let
    index = fn.parameters(1)[0]
    more = fn.emit(CompareOp, [BoolType], [index, stop])[0]
  fn.instructions[^1].comparison = LessComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([more]), edges: Span(first: 1, count: 2))
  fn.edge(2, [])
  fn.edge(5, [])
  discard fn.parameters(0)
  let
    lowBit = fn.emit(AndOp, [Int64Type], [index, one])[0]
    even = fn.emit(CompareOp, [BoolType], [lowBit, zero])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([even]), edges: Span(first: 3, count: 2))
  fn.edge(3, [])
  fn.edge(4, [])
  discard fn.parameters(0)
  let count = fn.emit(LoadOp, [Int64Type], [addrCount])[0]
  fn.instructions[^1].volatile = isVolatile
  let plusOne = fn.emit(AddOp, [Int64Type], [count, one])[0]
  discard fn.emit(StoreOp, [], [addrCount, plusOne])
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 5, count: 1))
  fn.edge(4, [])
  discard fn.parameters(0)
  let next = fn.emit(AddOp, [Int64Type], [index, stride])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 6, count: 1))
  fn.edge(1, [next])
  discard fn.parameters(0)
  let finalCount = fn.emit(LoadOp, [Int64Type], [addrCount])[0]
  result.functions[1] = fn
  result.storeResult(finalCount)

for (start, limit, step, isVolatile) in [
    (0'i64, 64'i64, 1'i64, false), (-3'i64, 70'i64, 1'i64, false),
    (62'i64, 65'i64, 1'i64, false), (72'i64, 71'i64, 1'i64, false),
    (int64.high - 10, int64.high, 1'i64, false),
    (0'i64, 63'i64, 1'i64, false), (0'i64, 70'i64, 2'i64, false),
    (0'i64, 70'i64, 1'i64, true)]:
  let
    module = guardedModule(start, limit, step, isVolatile)
    code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  doAssert ("\x57\x04\x40" in code) == (limit >= 64 and step == 1 and not isVolatile)
  var i = start
  var expected = 0'i64
  while i < limit:
    if (i and 1) == 0:
      inc expected
    i += step
  discard module.execute(expected)

proc dotModule(count: int, separate, isVolatile: bool): tuple[
    module: IrModule, expected: int64] =
  ## Build a full-range reduction, with either two bases or two offsets.
  ## The first pair sum overflows signed i32 and the next is its minimum
  ## possible negative counterpart for signed i16 inputs.
  const
    xs = [-32768, -32768, -32768, -32768, -7, 121, 678, 32767]
    ys = [-32768, -32768, 32767, 32767, 100, -111, 432, -222]
  result.module = moduleForTest()
  var fn = result.module.functions[1]
  fn.slots.add(IrSlot(byteCount: int32(count * 4), alignment: 1))
  let
    base = fn.emit(SlotAddressOp, [AddressType], [])[0]
    size = fn.constant(Int64Type, uint64(count * 2))
    second = fn.emit(OffsetAddressOp, [AddressType], [base, size])[0]
    zero = fn.constant(Int64Type, 0)
    stride = fn.constant(Int64Type, 2)
    seed = fn.constant(Int64Type, 73)
  result.expected = 73
  for i in 0 ..< count:
    # Vary later groups to catch repeated or skipped loads after unrolling.
    let x = if i < xs.len: xs[i] else: i * 37 - 444
    let y = if i < ys.len: ys[i] else: 791 - i * 23
    result.expected += int64(x) * int64(y)
    for (pointer, value) in [(base, x), (second, y)]:
      let v = fn.constant(Int16Type, cast[uint64](int64(value)))
      discard fn.emit(StoreOp, [], [pointer, v])
      fn.instructions[^1].offset = i * 2
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 0, count: 1))
  fn.edge(1, [zero, seed])
  let
    header = fn.parameters(2)
    more = fn.emit(CompareOp, [BoolType], [header[0], size])[0]
  fn.instructions[^1].comparison = LessComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([more]), edges: Span(first: 1, count: 2))
  fn.edge(2, [])
  fn.edge(3, [])
  discard fn.parameters(0)
  let
    p = fn.emit(OffsetAddressOp, [AddressType], [base, header[0]])[0]
    a = fn.emit(LoadOp, [Int16Type], [p])[0]
  fn.instructions[^1].volatile = isVolatile
  let
    left = fn.emit(ConvertOp, [Int64Type], [a],
      conversion = SignExtendConversion)[0]
    q = if separate:
        fn.emit(OffsetAddressOp, [AddressType], [second, header[0]])[0]
      else: p
    b = fn.emit(LoadOp, [Int16Type], [q])[0]
  if not separate:
    fn.instructions[^1].offset = count * 2
  let
    right = fn.emit(ConvertOp, [Int64Type], [b],
      conversion = SignExtendConversion)[0]
    product = fn.emit(MultiplyOp, [Int64Type], [left, right])[0]
    sum = fn.emit(AddOp, [Int64Type], [header[1], product])[0]
    next = fn.emit(AddOp, [Int64Type], [header[0], stride])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 3, count: 1))
  fn.edge(1, [next, sum])
  discard fn.parameters(0)
  result.module.functions[1] = fn
  result.module.storeResult(header[1])

for (count, separate, isVolatile) in [(7, true, false), (8, false, false),
    (19, true, false), (33, false, false), (64, true, false), (16, true, true)]:
  let
    (module, expected) = dotModule(count, separate, isVolatile)
    code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  doAssert ("\xfd\xba\x01" in code) == (count >= 8 and not isVolatile)
  discard module.execute(expected)

for left in [3'u64, 9'u64]:
  # Select between two arguments on edges to the same successor.
  var choice = moduleForTest()
  var fn = choice.functions[1]
  let
    x = fn.constant(Int64Type, left)
    y = fn.constant(Int64Type, 7)
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 0, count: 1))
  fn.edge(1, [])
  discard fn.parameters(0)
  let less = fn.emit(CompareOp, [BoolType], [x, y])[0]
  fn.instructions[^1].comparison = LessComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([less]), edges: Span(first: 1, count: 2))
  fn.edge(2, [x])
  fn.edge(2, [y])
  let value = fn.parameters(1)[0]
  choice.functions[1] = fn
  choice.storeResult(value)
  let code = emitWasmIr(choice, runtime, 1, @[]).bodies[^1]
  doAssert "\x53\x1b" in code
  discard choice.execute(min(int64(left), 7))

proc weightedModule(count: int, maxByte, ceiling: int64, isVolatile: bool):
    tuple[module: IrModule, expected: int64] =
  ## Compute a reference with both guards intact, including skipped bytes.
  const seed = 13'i64
  result.module = moduleForTest()
  var fn = result.module.functions[1]
  fn.slots.add(IrSlot(byteCount: int32(count), alignment: 1))
  let
    base = fn.emit(SlotAddressOp, [AddressType], [])[0]
    zero = fn.constant(Int64Type, 0)
    one = fn.constant(Int64Type, 1)
    start = fn.constant(Int64Type, uint64(seed))
    size = fn.constant(Int64Type, uint64(count))
    threshold = fn.constant(Int64Type, uint64(maxByte))
    limit = fn.constant(Int64Type, uint64(ceiling))
  result.expected = seed
  for i in 0 ..< count:
    let
      x = [0'i64, 1, 16, 17, 255, 128, 3, 15, 4, 5, 6][i mod 11]
      v = fn.constant(UInt8Type, uint64(x))
      next = result.expected + x * (i + 1)
    discard fn.emit(StoreOp, [], [base, v])
    fn.instructions[^1].offset = i
    if x <= maxByte and next <= ceiling:
      result.expected = next
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 0, count: 1))
  fn.edge(1, [start, zero])
  let
    header = fn.parameters(2)
    sum = header[0]
    index = header[1]
    more = fn.emit(CompareOp, [BoolType], [index, size])[0]
  fn.instructions[^1].comparison = LessComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([more]), edges: Span(first: 1, count: 2))
  fn.edge(2, [])
  fn.edge(5, [])
  discard fn.parameters(0)
  let
    p = fn.emit(OffsetAddressOp, [AddressType], [base, index])[0]
    value = fn.emit(LoadOp, [UInt8Type], [p])[0]
  fn.instructions[^1].volatile = isVolatile
  let
    extended = fn.emit(ConvertOp, [Int64Type], [value],
      conversion = ZeroExtendConversion)[0]
    accepted = fn.emit(CompareOp, [BoolType], [extended, threshold])[0]
  fn.instructions[^1].comparison = LessEqualComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([accepted]), edges: Span(first: 3, count: 2))
  fn.edge(3, [])
  fn.edge(4, [sum])
  discard fn.parameters(0)
  let
    operand = fn.emit(ConvertOp, [Int64Type], [value],
      conversion = ZeroExtendConversion)[0]
    weight = fn.emit(AddOp, [Int64Type], [index, one])[0]
    product = fn.emit(MultiplyOp, [Int64Type], [operand, weight])[0]
    candidate = fn.emit(AddOp, [Int64Type], [sum, product])[0]
    fits = fn.emit(CompareOp, [BoolType], [candidate, limit])[0]
  fn.instructions[^1].comparison = LessEqualComparison
  fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: fn.arguments([fits]), edges: Span(first: 5, count: 2))
  fn.edge(4, [candidate])
  fn.edge(4, [sum])
  let
    updated = fn.parameters(1)[0]
    step = fn.emit(AddOp, [Int64Type], [index, one])[0]
  fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: 7, count: 1))
  fn.edge(1, [updated, step])
  discard fn.parameters(0)
  result.module.functions[1] = fn
  result.module.storeResult(sum)

for (count, threshold, limit, volatileRead, vectorized) in [
    (7, 16'i64, 10000'i64, false, false), (8, 16'i64, 589'i64, false, true),
    (8, 16'i64, 588'i64, false, false), (15, 255'i64, 100000'i64, false, true),
    (24, 0'i64, 13'i64, false, true), (33, 128'i64, 100000'i64, false, true),
    (17, 16'i64, 110'i64, false, false), (16, 16'i64, 10000'i64, true, false)]:
  let
    (module, expected) = weightedModule(count, threshold, limit, volatileRead)
    code = emitWasmIr(module, runtime, 1, @[]).bodies[^1]
  doAssert ("\xfd\x02\x00\x00" in code) == vectorized
  discard module.execute(expected)

proc byteSpanModule(count: int, failAt = -1, poison = 13, stride = 1,
    isVolatile = false, varyingOffset = false, room = 64):
    tuple[module: IrModule, expected: int64] =
  ## The first and last bytes get different increments. Return a weighted
  ## digest of every byte plus a flag for taking either early exit.
  result.module = moduleForTest()
  var fn = result.module.functions[1]
  let
    base = fn.constant(AddressType, uint64(runtime.memoryPages * 65536 - room))
    zero = fn.constant(Int64Type, 0)
    one = fn.constant(Int64Type, 1)
    step = fn.constant(Int64Type, uint64(stride))
    last = fn.constant(Int64Type, uint64(count - 1))
    middle = fn.constant(Int64Type, 4)
    endDelta = fn.constant(Int64Type, 2)
    ceiling = fn.constant(Int64Type, 16)
    failure = fn.constant(Int64Type, 1000000)
  if failAt >= 0:
    let bad = fn.constant(UInt8Type, uint64(poison))
    discard fn.emit(StoreOp, [], [base, bad])
    fn.instructions[^1].offset = failAt

  template jump(dest: int, args: untyped) =
    fn.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
      edges: Span(first: int32(fn.edges.len), count: 1))
    fn.edge(dest, args)
  template branch(a, b, predicate, yes, yesValues, no, noValues: untyped) =
    let condition = fn.emit(CompareOp, [BoolType], [a, b])[0]
    fn.instructions[^1].comparison = predicate
    fn.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
      arguments: fn.arguments([condition]),
      edges: Span(first: int32(fn.edges.len), count: 2))
    fn.edge(yes, yesValues)
    fn.edge(no, noValues)

  jump(1, [zero])
  let index = fn.parameters(1)[0]
  branch(index, last, LessEqualComparison, 2, [], 10, [zero])
  discard fn.parameters(0)
  branch(index, zero, EqualComparison, 3, [one], 3, [middle])
  let left = fn.parameters(1)[0]
  branch(index, last, EqualComparison, 4, [endDelta], 4, [left])
  let
    delta = fn.parameters(1)[0]
    prefix = fn.emit(MultiplyOp, [Int64Type],
      [if varyingOffset: index else: one, zero])[0]
    offset = fn.emit(AddOp, [Int64Type], [prefix, index])[0]
  branch(delta, zero, GreaterComparison, 5, [], 8, [])
  discard fn.parameters(0)
  let
    source = fn.emit(OffsetAddressOp, [AddressType], [base, offset])[0]
    current = fn.emit(LoadOp, [UInt8Type], [source])[0]
  fn.instructions[^1].volatile = isVolatile
  let old = fn.emit(ConvertOp, [Int64Type], [current],
    conversion = ZeroExtendConversion)[0]
  branch(old, ceiling, LessComparison, 6, [], 10, [failure])
  discard fn.parameters(0)
  let
    value = fn.emit(ConvertOp, [Int64Type], [current],
      conversion = ZeroExtendConversion)[0]
    updated = fn.emit(AddOp, [Int64Type], [value, delta])[0]
  branch(updated, ceiling, LessEqualComparison, 7, [], 10, [failure])
  discard fn.parameters(0)
  let
    dest = fn.emit(OffsetAddressOp, [AddressType], [base, offset])[0]
    byteValue = fn.emit(ConvertOp, [UInt8Type], [updated],
      conversion = TruncateConversion)[0]
  discard fn.emit(StoreOp, [], [dest, byteValue])
  jump(8, [])
  discard fn.parameters(0)
  branch(index, last, EqualComparison, 10, [zero], 9, [])
  discard fn.parameters(0)
  let next = fn.emit(AddOp, [Int64Type], [index, step])[0]
  jump(1, [next])

  var digest = fn.parameters(1)[0]
  for i in 0 ..< min(count + 1, room):
    let v = fn.emit(LoadOp, [UInt8Type], [base])[0]
    fn.instructions[^1].offset = i
    let
      wide = fn.emit(ConvertOp, [Int64Type], [v], conversion = ZeroExtendConversion)[0]
      weight = fn.constant(Int64Type, uint64(i + 1))
      term = fn.emit(MultiplyOp, [Int64Type], [wide, weight])[0]
    digest = fn.emit(AddOp, [Int64Type], [digest, term])[0]
  result.module.functions[1] = fn
  result.module.storeResult(digest)

  var data = newSeq[int](room)
  if failAt >= 0:
    data[failAt] = poison
  for i in countup(0, count - 1, stride):
    let amount = if i == count - 1: 2 elif i == 0: 1 else: 4
    if data[i] + amount > 16:
      result.expected = 1000000
      break
    data[i] += amount
  for i, n in data:
    result.expected += int64(n * (i + 1))

proc checkSpan(sample: tuple[module: IrModule, expected: int64], vectorized: bool) =
  let code = emitWasmIr(sample.module, runtime, 1, @[]).bodies[^1]
  doAssert ("\xfd\x28\xfd\x53" in code) == vectorized
  discard sample.module.execute(sample.expected)

for count in [1, 5, 6, 10, 18, 33, 39]:
  checkSpan(byteSpanModule(count), true)
for at in [1, 8, 16, 19, 26, 28]:
  checkSpan(byteSpanModule(30, at), true)
checkSpan(byteSpanModule(30, 7, poison = 12), true)
checkSpan(byteSpanModule(30, 2, poison = 255, room = 3), true)
checkSpan(byteSpanModule(30, stride = 2), false)
checkSpan(byteSpanModule(30, isVolatile = true), false)
checkSpan(byteSpanModule(30, varyingOffset = true), false)

for sectionIndex in [4, 5]:
  var invalid = runtime
  invalid.sections[sectionIndex][if sectionIndex == 4: 2 else: 1] = char(1)
  var invalidBytes = "\0asm\x01\0\0\0"
  for id in [1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 10, 11, 13]:
    if invalid.sections[id].len > 0:
      invalidBytes.section(id, invalid.sections[id])
  rejected = false
  try:
    discard parseModule(invalidBytes)
  except BackendError:
    rejected = true
  doAssert rejected, "A memory32/table32 runtime must be rejected"

if runner.len == 0:
  echo "IR WASM binaries checked; install wasmtime to execute them"
else:
  echo "IR WASM selector checks passed"
