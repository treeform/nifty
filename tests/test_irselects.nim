import nifty/backend/[context, engine, irchecks, iroptimizations, memories]

when defined(linux):
  {.passL: "-lm".}

proc clearExceptions(excepts: cint): cint
  {.importc: "feclearexcept", header: "<fenv.h>".}
  ## Clears the native thread's floating exception flags.

proc testExceptions(excepts: cint): cint
  {.importc: "fetestexcept", header: "<fenv.h>".}
  ## Reads the native thread's floating exception flags.

var
  AllExceptions {.importc: "FE_ALL_EXCEPT", header: "<fenv.h>".}: cint
  InvalidException {.importc: "FE_INVALID", header: "<fenv.h>".}: cint
  OverflowException {.importc: "FE_OVERFLOW", header: "<fenv.h>".}: cint


proc arguments(function: var IrFunction,
    values: openArray[ValueId]): Span =
  ## Appends an ordered test operand list.
  result = Span(first: int32(function.operands.len), count: int32(values.len))
  function.operands.add(values)

proc instruction(function: var IrFunction, op: IrOpcode,
    values: openArray[ValueId], kind = Int64Type, bits = 0'u64,
    offset = 0'i64, count = 1): ValueId =
  ## Appends one explicitly typed operation in the active block.
  result = ValueId(function.values.len)
  let span = function.arguments(values)
  for i in 0 ..< count:
    function.values.add(IrValue(valueType: kind))
  function.instructions.add(IrInstruction(op: op, bits: bits, offset: offset,
    conversion: BitcastConversion, alignment: 1,
    results: Span(first: int32(result), count: int32(count)), arguments: span))
  inc function.blocks[^1].instructions.count

proc newBlock(function: var IrFunction,
    kinds: openArray[IrType] = []): seq[ValueId] =
  ## Defines consecutive SSA parameters at a new test block.
  let first = int32(function.values.len)
  for kind in kinds:
    result.add(ValueId(function.values.len))
    function.values.add(IrValue(valueType: kind))
  function.blocks.add(IrBlock(parameters:
    Span(first: first, count: int32(kinds.len)),
    instructions: Span(first: int32(function.instructions.len))))

proc function(name: string): IrFunction =
  ## Creates a storage ABI routine with exact payload inputs and outputs.
  result = IrFunction(name: name, failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  discard result.newBlock(result.signature.parameters)

proc edge(function: var IrFunction, target: int,
    values: openArray[ValueId] = []): int32 =
  ## Appends a transfer into a successor's SSA parameters.
  result = int32(function.edges.len)
  function.edges.add(IrEdge(target: BlockId(target),
    arguments: function.arguments(values)))

proc jump(function: var IrFunction, target: int,
    values: openArray[ValueId] = []) =
  ## Ends the active block with an ordered parameterized jump.
  function.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
    edges: Span(first: function.edge(target, values), count: 1))

proc branch(function: var IrFunction, condition: ValueId, yes, no: int,
    yesValues: openArray[ValueId] = [], noValues: openArray[ValueId] = []) =
  ## Ends the active block with two explicit parameterized successors.
  let first = function.edge(yes, yesValues)
  discard function.edge(no, noValues)
  function.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
    arguments: function.arguments([condition]),
    edges: Span(first: first, count: 2))

proc finish(function: var IrFunction, value: ValueId) =
  ## Stores one exact payload before returning from a storage ABI routine.
  discard function.instruction(StoreOp, [ValueId(2), value], count = 0)
  function.blocks[^1].terminator.kind = ReturnTerminator

proc selected(function: IrFunction): int =
  ## Counts live typed choices after optimization and CFG cleanup.
  for data in function.blocks:
    for index in data.instructions.indices:
      if function.instructions[index].op == SelectOp:
        inc result

proc payloads(kind: IrType, parameters: bool): IrFunction =
  ## Merges exact floating payloads with optional parameterized diamond arms.
  result = function("payloads")
  let
    condition = result.instruction(LoadOp, [ValueId(1)], BoolType)
    yes = result.instruction(LoadOp, [ValueId(1)], kind, offset = 8)
    no = result.instruction(LoadOp, [ValueId(1)], kind, offset = 16)
  if parameters:
    result.branch(condition, 1, 2, [yes], [no])
    let left = result.newBlock([kind])[0]
    result.jump(3, [left])
    let right = result.newBlock([kind])[0]
    result.jump(3, [right])
    let joined = result.newBlock([kind])[0]
    result.finish(joined)
  else:
    result.branch(condition, 1, 1, [yes], [no])
    let joined = result.newBlock([kind])[0]
    result.finish(joined)

  # Keep the condition live after the branch or its predicated replacement.
  discard result.instruction(StoreOp, [ValueId(2), condition],
    offset = 8, count = 0)

var integer = function("integer")
let
  integerCondition = integer.instruction(LoadOp, [ValueId(1)], BoolType)
  integerInput = integer.instruction(LoadOp, [ValueId(1)], offset = 8)
integer.branch(integerCondition, 1, 2)
discard integer.newBlock()
let
  bias = integer.instruction(ConstantOp, [], bits = 3)
  sum = integer.instruction(AddOp, [integerInput, bias])
integer.jump(3, [sum])
discard integer.newBlock()
let
  factor = integer.instruction(ConstantOp, [], bits = 2)
  product = integer.instruction(MultiplyOp, [integerInput, factor])
integer.jump(3, [product])
let integerResult = integer.newBlock([Int64Type])[0]
integer.finish(integerResult)

var calls: int64
proc observe(value: int64): int64 {.cdecl, raises: [].} =
  ## Records whether an originally conditional host call was executed.
  calls += value
  value

proc guarded(op: IrOpcode): IrFunction =
  ## Retains an unsafe operation behind its original conditional arm.
  result = function("guarded" & $op)
  let
    condition = result.instruction(LoadOp, [ValueId(1)], BoolType)
    seven = result.instruction(ConstantOp, [], bits = 7)
    zero = result.instruction(ConstantOp, [], bits = 0)
    nilAddress = result.instruction(ConstantOp, [], AddressType)
  result.branch(condition, 1, 2)
  discard result.newBlock()
  result.jump(3, [seven])
  discard result.newBlock()
  let value = case op
    of HostCallOp:
      result.instruction(HostCallOp, [seven])
    of LoadOp:
      result.instruction(LoadOp, [nilAddress])
    of DivideOp:
      result.instruction(DivideOp, [seven, zero])
    else:
      let floating = result.instruction(ConstantOp, [], Float64Type,
        bits = 0x7ff8000000001234'u64)
      let converted = result.instruction(ConvertOp, [floating])
      result.instructions[^1].conversion = FloatIntegerConversion
      converted
  result.jump(3, [value])
  let joined = result.newBlock([Int64Type])[0]
  result.finish(joined)

proc guardedFloating(op: IrOpcode): IrFunction =
  ## Keeps signaling comparisons and overflowing arithmetic in untaken arms.
  result = function("guardedFloating" & $op)
  let
    condition = result.instruction(LoadOp, [ValueId(1)], BoolType)
    left = result.instruction(LoadOp, [ValueId(1)], Float64Type, offset = 8)
    right = result.instruction(LoadOp, [ValueId(1)], Float64Type, offset = 16)
    kind = if op == CompareOp: BoolType else: Float64Type
  result.branch(condition, 1, 2)
  discard result.newBlock()
  let safe = result.instruction(ConstantOp, [], kind,
    bits = if op == CompareOp: 1'u64 else: cast[uint64](7.0))
  result.jump(3, [safe])
  discard result.newBlock()
  let value = result.instruction(op, [left, right], kind)
  result.jump(3, [value])
  let joined = result.newBlock([kind])[0]
  result.finish(joined)

proc triangle(reverse, unsafe: bool): IrFunction =
  ## One edge bypasses the arm, including parameter forwarding on the arm.
  result = function("triangle" & $reverse & $unsafe)
  let
    condition = result.instruction(LoadOp, [ValueId(1)], BoolType)
    yes = result.instruction(LoadOp, [ValueId(1)], Float64Type, offset = 8)
    no = result.instruction(LoadOp, [ValueId(1)], Float64Type, offset = 16)
  if reverse: result.branch(condition, 2, 1, [no], [yes])
  else: result.branch(condition, 1, 2, [yes], [no])
  let input = result.newBlock([Float64Type])[0]
  let value = if unsafe:
    result.instruction(MultiplyOp, [input, input], Float64Type)
  else: result.instruction(NegateOp, [input], Float64Type)
  result.jump(2, [value])
  let joined = result.newBlock([Float64Type])[0]
  result.finish(joined)

proc execute(module: IrModule, optimized: bool) =
  ## Emits both targets and executes exact payload and speculation checks.
  verifyIr(module)
  for target in NativeTarget:
    let image = emitNative(module, target)
    when defined(arm64) or defined(amd64):
      let nativeTarget = when defined(arm64): Arm64Target else: Amd64Target
      if target == nativeTarget:
        var
          buffer = initCodeBuffer(image.bytes)
          hosts = [cast[pointer](observe)]
          ctx = RuntimeContext(hosts: hosts.addr)
        type Entry = proc(ctx, input, output, reserved: pointer)
          {.cdecl, raises: [].}
        proc run(index: int, condition, yes, no: uint64): uint64 =
          ## Calls a single routine with three explicitly initialized inputs.
          var input = [condition, yes, no]
          var output: array[2, uint64]
          let entry = cast[Entry](cast[uint](buffer.entry()) +
            uint(image.offsets[index]))
          entry(ctx.addr, input.addr, output.addr, nil)
          doAssert input == [condition, yes, no]
          if index in 1 .. 4:
            doAssert output[1] == condition
          output[0]
        for flag in [0'u64, 1'u64]:
          doAssert run(0, flag, 10, 0) == (if flag == 1: 13'u64 else: 20'u64)
          for index in 1 .. 4:
            let single = index in [1, 2]
            for bits in [0'u64, 0x8000000000000000'u64,
                0x7fc01234'u64, 0x7f801234'u64,
                0x7ff8000000001234'u64, 0x7ff0000000001234'u64,
                0xffffffffffffffff'u64]:
              let
                yes = if single: bits and 0xffffffff'u64 else: bits
                no = if single: 0x80000000'u64 else: 0x8000000000000000'u64
              doAssert run(index, flag, yes, no) ==
                (if flag == 1: yes else: no)
        calls = 0
        doAssert run(5, 1, 0, 0) == 7
        doAssert calls == 0
        doAssert run(5, 0, 0, 0) == 7
        doAssert calls == 7
        for index in 6 .. 8:
          doAssert run(index, 1, 0, 0) == 7
        for index in 9 .. 12:
          let
            left = if index == 9: 0x7ff0000000001234'u64
              else: 0x7fefffffffffffff'u64
            right = if index == 9: 0'u64
              elif index == 10: 0x7fefffffffffffff'u64
              elif index == 11: 0xffefffffffffffff'u64
              else: cast[uint64](2.0)
            expected = if index == 9: 1'u64 else: cast[uint64](7.0)
          doAssert clearExceptions(AllExceptions) == 0
          doAssert run(index, 1, left, right) == expected
          doAssert testExceptions(AllExceptions) == 0
          doAssert clearExceptions(AllExceptions) == 0
          discard run(index, 0, left, right)
          let observed = testExceptions(AllExceptions)
          if index == 9:
            doAssert (observed and InvalidException) != 0
          else:
            doAssert (observed and OverflowException) != 0
        for index in 13 .. 14:
          for flag in [0'u64, 1'u64]:
            for bits in [0'u64, 0x8000000000000000'u64, 0x7ff0000000001234'u64]:
              let active = (flag == 1) == (index == 13)
              doAssert clearExceptions(AllExceptions) == 0
              doAssert run(index, flag, bits, cast[uint64](7.0)) ==
                (if active: bits xor (1'u64 shl 63) else: cast[uint64](7.0))
              doAssert testExceptions(AllExceptions) == 0
        for index in 15 .. 16:
          let inactive = if index == 15: 0'u64 else: 1'u64
          doAssert clearExceptions(AllExceptions) == 0
          doAssert run(index, inactive, 0x7fefffffffffffff'u64, cast[uint64](7.0)) == cast[uint64](7.0)
          doAssert testExceptions(AllExceptions) == 0
        doAssert clearExceptions(AllExceptions) == 0
        buffer.release()
  if optimized:
    doAssert module.functions[0].selected() > 0
    for index in 1 .. 4:
      doAssert module.functions[index].selected() > 0
    for index in 5 .. 12:
      doAssert module.functions[index].selected() == 0
    for index in 13 .. 14:
      doAssert module.functions[index].selected() > 0
    for index in 15 .. 16:
      doAssert module.functions[index].selected() == 0

var module = IrModule(pointerBytes: 8, functions: @[
  integer, payloads(Float32Type, false), payloads(Float32Type, true),
  payloads(Float64Type, false), payloads(Float64Type, true),
  guarded(HostCallOp), guarded(LoadOp), guarded(DivideOp), guarded(ConvertOp),
  guardedFloating(CompareOp), guardedFloating(AddOp),
  guardedFloating(SubtractOp), guardedFloating(MultiplyOp),
  triangle(false, false), triangle(true, false),
  triangle(false, true), triangle(true, true)],
  hosts: @[IrHost(name: "observe", failureMode: NoFailCall,
    signature: IrSignature(parameters: @[Int64Type], returns: @[Int64Type]))])
module.execute(false)
optimizeIr(module, DefaultIrOptimizations + {SelectIrValues})
module.execute(true)
echo "IR select predication and exact payloads passed"
