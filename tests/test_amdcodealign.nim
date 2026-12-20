## Loop alignment survives cache reuse, relocation, and direct-call patching.
import nifty/backend/[amds, engine, memories]

var padding: XAssembler
var entries: seq[int]
for length in 0 .. 31:
  padding.alignCode(32)
  entries.add(padding.code.len)
  for i in 0 ..< length: padding.emit(0x90)
  padding.alignCode(32)
  doAssert padding.code.len mod 32 == 0
  padding.loadImmediate(Rax, 42)
  padding.returnToCaller()
when defined(amd64):
  type PaddingEntry = proc(): uint64 {.cdecl.}
  var memory = initCodeBuffer(padding.code)
  for offset in entries:
    let entry = cast[PaddingEntry](cast[uint](memory.entry()) + uint(offset))
    doAssert entry() == 42
  memory.release()

proc routine(name: string): IrFunction =
  result = IrFunction(name: name, failureMode: NoFailCall,
    signature: IrSignature(parameters:
      @[AddressType, AddressType, AddressType, AddressType]))
  for i in 0 ..< 4: result.values.add(IrValue(valueType: AddressType))
  result.blocks.add(IrBlock(parameters: Span(first: 0, count: 4)))

proc args(f: var IrFunction, values: openArray[ValueId]): Span =
  result = Span(first: int32(f.operands.len), count: int32(values.len))
  f.operands.add(values)

proc emit(f: var IrFunction, op: IrOpcode, values: openArray[ValueId],
    kind = Int64Type, bits = 0'u64, target = 0'i32): ValueId =
  result = ValueId(f.values.len)
  let count = if op in {StoreOp, CallOp}: 0'i32 else: 1'i32
  if count > 0: f.values.add(IrValue(valueType: kind))
  f.instructions.add(IrInstruction(op: op, arguments: f.args(values),
    results: Span(first: int32(result), count: count), bits: bits,
    alignment: 1, target: target, comparison: LessComparison))
  inc f.blocks[^1].instructions.count

proc edge(f: var IrFunction, target: int32, values: openArray[ValueId]) =
  f.edges.add(IrEdge(target: BlockId(target), arguments: f.args(values)))

proc driver(filler: int): IrFunction =
  result = routine("driver")
  for i in 0 ..< filler:
    discard result.emit(ConstantOp, [], bits = uint64(i))
  discard result.emit(CallOp, [ValueId(0), ValueId(1), ValueId(2), ValueId(3)],
    target = 1)
  result.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator)

var module = IrModule(pointerBytes: 8, functions: @[driver(0)])
var loop = routine("sum")
let limit = loop.emit(LoadOp, [ValueId(1)])
let zero = loop.emit(ConstantOp, [])
let one = loop.emit(ConstantOp, [], bits = 1)
loop.edge(1, [zero, zero])
loop.blocks[0].terminator = IrTerminator(kind: JumpTerminator,
  edges: Span(first: 0, count: 1))
let sum = ValueId(loop.values.len)
let index = ValueId(loop.values.len + 1)
loop.values.add([IrValue(valueType: Int64Type), IrValue(valueType: Int64Type)])
loop.blocks.add(IrBlock(parameters: Span(first: int32(sum), count: 2),
  instructions: Span(first: int32(loop.instructions.len))))
let condition = loop.emit(CompareOp, [index, limit], BoolType)
loop.edge(2, [])
loop.edge(3, [])
loop.blocks[^1].terminator = IrTerminator(kind: BranchTerminator,
  arguments: loop.args([condition]), edges: Span(first: 1, count: 2))
loop.blocks.add(IrBlock(instructions: Span(first: int32(loop.instructions.len))))
let nextSum = loop.emit(AddOp, [sum, index])
let nextIndex = loop.emit(AddOp, [index, one])
loop.edge(1, [nextSum, nextIndex])
loop.blocks[^1].terminator = IrTerminator(kind: JumpTerminator,
  edges: Span(first: 3, count: 1))
loop.blocks.add(IrBlock(instructions: Span(first: int32(loop.instructions.len))))
discard loop.emit(StoreOp, [ValueId(2), sum])
loop.blocks[^1].terminator = IrTerminator(kind: ReturnTerminator)
module.functions.add(loop)
var trap = routine("trap")
trap.blocks[0].terminator = IrTerminator(kind: UnreachableTerminator)
module.functions.add(trap)

proc check(image: NativeImage) =
  for offset in image.offsets: doAssert offset mod 32 == 0
  # This small loop has one backward near branch; check its actual encoded
  # target. A rotated loop ends in a conditional branch into its aligned body.
  var backedges = 0
  for position in image.offsets[1] ..< image.offsets[2] - 5:
    let size =
      if image.bytes[position] == 0xe9: 1
      elif image.bytes[position] == 0x0f and
        (image.bytes[position + 1] and 0xf0) == 0x80: 2
      else: 0
    if size == 0: continue
    var bits = 0'u32
    for i in 0 ..< 4:
      bits = bits or (uint32(image.bytes[position + size + i]) shl (8 * i))
    let target = int64(position + size + 4) + int64(cast[int32](bits))
    if target >= image.offsets[1] and target < position:
      doAssert target mod 32 == 0
      inc backedges
  doAssert backedges == 1
  when defined(amd64):
    type Entry = proc(context, arguments, returned, reserved: pointer) {.cdecl.}
    var memory = initCodeBuffer(image.bytes)
    let entry = cast[Entry](cast[uint](memory.entry()) + uint(image.offsets[0]))
    for n in [0'i64, 1, 2, 17, 1000]:
      var input = n
      var output = -1'i64
      entry(nil, addr input, addr output, nil)
      doAssert output == n * (n - 1) div 2
    memory.release()

check(emitNative(module, Amd64Target))
var cache: NativeCodeCache
let first = emitNative(module, Amd64Target, addr cache)
check(first)
check(emitNative(module, Amd64Target, addr cache))
doAssert cache.misses == 3 and cache.hits == 3
module.functions[0] = driver(40)
let relocated = emitNative(module, Amd64Target, addr cache)
doAssert relocated.offsets[1] != first.offsets[1]
doAssert cache.misses == 4 and cache.hits == 5
check(relocated)
echo "AMD64 padding, loop targets, and cached relocation checks passed"
