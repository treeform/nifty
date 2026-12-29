## Shared scalar programs for the opt-in packet experiment and benchmark.
import nifty/backend/[irs, irpackets]

proc args(f: var IrFunction, inputs: openArray[ValueId]): Span =
  result = Span(first: int32(f.operands.len), count: int32(inputs.len))
  f.operands.add(inputs)

proc operation(f: var IrFunction, op: IrOpcode, inputs: openArray[ValueId],
    bits = 0'u64, target = 0'i32): ValueId =
  result = ValueId(f.values.len)
  f.values.add(IrValue(valueType: Float32Type))
  f.instructions.add(IrInstruction(op: op, arguments: f.args(inputs),
    results: Span(first: int32(result), count: 1), bits: bits, target: target))
  inc f.blocks[0].instructions.count

proc unary(name: string): IrFunction =
  IrFunction(name: name, directOnly: true, failureMode: NoFailCall,
    signature: IrSignature(parameters: @[AddressType, Float32Type], returns: @[Float32Type]),
    values: @[IrValue(valueType: AddressType), IrValue(valueType: Float32Type)],
    blocks: @[IrBlock(parameters: Span(count: 2))])

proc finish(f: var IrFunction, value: ValueId) =
  f.blocks[0].terminator = IrTerminator(kind: ReturnTerminator,
    arguments: f.args([value]))

proc packetFixture*(identity = false, binary = false): IrModule =
  ## main(x) calls step(x) repeatedly; helper calls stay present before inlining.
  result = IrModule(pointerBytes: 8)
  result.functions.add(floatMap(1))
  var main = unary("main")
  if identity:
    main.finish(ValueId(1))
    result.functions.add(main)
    return
  var value = ValueId(1)
  for i in 0 ..< 6:
    let inputs = if binary: @[ValueId(0), value, ValueId(1)]
      else: @[ValueId(0), value]
    value = main.operation(CallOp, inputs, target = 2)
  main.finish(value)
  result.functions.add(main)
  var step = unary("step")
  if binary:
    step.signature.parameters.add(Float32Type)
    step.values.add(IrValue(valueType: Float32Type))
    inc step.blocks[0].parameters.count
  let
    scale = step.operation(ConstantOp, [], uint64(cast[uint32](0.875'f32)))
    bias = step.operation(ConstantOp, [], uint64(cast[uint32](0.125'f32)))
    product = step.operation(MultiplyOp, [ValueId(1), scale])
    shifted = step.operation(AddOp, [product, if binary: ValueId(2) else: bias])
    subtracted = step.operation(SubtractOp, [shifted, scale])
    divided = step.operation(DivideOp, [subtracted, scale])
  step.finish(divided)
  result.functions.add(step)

proc addMaps*(module: var IrModule): seq[int] =
  for i in 0 .. 2:
    result.add(module.functions.len)
    module.functions.add(floatMap(1))
    if i > 0:
      let packet = module.vectorizeFloatMap(result[^1],
        if i == 1: ScalarPacketTail else: MaskedPacketTail)
      doAssert packet.accepted, packet.reason
