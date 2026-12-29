## Cleanup exposes small leaves after the first caller has already been visited.
import nifty/scriptnativeir
import nifty/backend/[engine, irchecks, memories]

proc function(name: string, parameters: seq[IrType],
    returns: seq[IrType] = @[], private = false): IrFunction =
  result = IrFunction(name: name, failureMode: NoFailCall, directOnly: private,
    signature: IrSignature(parameters: parameters, returns: returns))
  for kind in parameters: result.values.add(IrValue(valueType: kind))
  result.blocks = @[IrBlock(parameters: Span(count: int32(parameters.len)),
    terminator: IrTerminator(kind: ReturnTerminator))]

proc emit(fn: var IrFunction, op: IrOpcode, inputs: openArray[ValueId],
    kind = Int64Type, target = 0'i32, bits = 0'u64, count = 1): ValueId =
  result = ValueId(fn.values.len)
  let args = Span(first: int32(fn.operands.len), count: int32(inputs.len))
  fn.operands.add(inputs)
  for i in 0 ..< count: fn.values.add(IrValue(valueType: kind))
  fn.instructions.add(IrInstruction(op: op, arguments: args, target: target,
    bits: bits, results: Span(first: int32(result), count: int32(count)),
    alignment: 1, location: NoLocation))
  inc fn.blocks[0].instructions.count

const Abi = @[AddressType, AddressType, AddressType, AddressType]
var module = IrModule(pointerBytes: 8)
var entry = function("entry", Abi)
discard entry.emit(CallOp, [ValueId(0), ValueId(1), ValueId(2), ValueId(3)],
  target = 1, count = 0)
let eight = entry.emit(ConstantOp, [], Int64Type, bits = 8)
let input = entry.emit(OffsetAddressOp, [ValueId(1), eight], AddressType)
let output = entry.emit(OffsetAddressOp, [ValueId(2), eight], AddressType)
discard entry.emit(CallOp, [ValueId(0), input, output, ValueId(3)],
  target = 3, count = 0)
module.functions.add(entry)
for kind in [Int64Type, Float64Type]:
  let identityId = int32(module.functions.len + 1)
  var large = function("shrinksToLeaf", Abi, private = true)
  var value = large.emit(LoadOp, [ValueId(1)], kind)
  for i in 0 ..< 100:
    value = large.emit(CallOp, [ValueId(0), value], kind, target = identityId)
  discard large.emit(StoreOp, [ValueId(2), value], count = 0)
  var identity = function("identity", @[AddressType, kind], @[kind], private = true)
  identity.operands = @[ValueId(1)]
  identity.blocks[0].terminator.arguments = Span(count: 1)
  module.functions.add(large)
  module.functions.add(identity)
verifyIr(module)
let original = module.dumpModule()
var optimized = module
discard optimized.optimizeScriptNative()
verifyIr(optimized)
doAssert module.dumpModule() == original
doAssert optimized.functions.len == module.functions.len
var remaining = 0
for item in optimized.functions[0].instructions:
  if item.op == CallOp: inc remaining
when not defined(niftyNoScriptLeafInlining) and
    not defined(niftyNoScriptInlining) and not defined(niftyNoScriptLocalOptimization):
  doAssert remaining == 0
else:
  doAssert remaining == 2

var cases = 0
for target in NativeTarget:
  var cache: NativeCodeCache
  for image in [emitNative(optimized, target, addr cache),
      emitNative(optimized, target, addr cache)]:
    doAssert image.offsets.len == 5
    when NativeSupported:
      const local = when Arm64Supported: Arm64Target else: Amd64Target
      if target == local:
        var code = initCodeBuffer(image.bytes)
        type Entry = proc(context, args, output, arena: pointer) {.cdecl, raises: [].}
        let invoke = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
        var seed = 0x17b4c962e953a08d'u64
        var inputs = @[0'u64, 1, uint64.high, 0x8000000000000000'u64,
          0x7ff0000000000000'u64, 0xfff0000000000000'u64,
          0x7ff8000000000042'u64, 0x0000000000000001'u64]
        for i in 0 ..< 256:
          seed = seed * 6364136223846793005'u64 + 1442695040888963407'u64
          inputs.add(seed)
        for bits in inputs:
          var input = [bits, bits]
          let before = input
          var output = [11'u64, 22, 33, 44]
          invoke(nil, addr input[0], addr output[1], nil)
          doAssert input == before
          doAssert output == [11'u64, bits, bits, 44'u64]
          inc cases
        code.release()
echo "Late tiny-leaf exact-value and cache cases: ", cases
