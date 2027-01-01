## Specialize checked increments of an int64 table indexed by a byte stream.
import irs, irwasmblocks, wasmbinaries

const
  CounterBlock = 4096 # Amortize a direct call and the initial scan.
  TableBytes = 256 * 8

type WasmCounters* = object
  index*, source*, table*: int32
  count*, ceiling*: int64

proc selectWasmCounters*(fn: IrFunction, entry: int,
    literals: seq[int64]): WasmCounters {.raises: [].} =
  ## The only memory effects must be reading the next byte and incrementing
  ## that byte's counter when it is below the ceiling.
  template edge(data, arm: untyped): IrEdge =
    fn.edges[data.terminator.edges.first + arm]
  template arg(item, n: untyped): int32 =
    int32(fn.operands[item.arguments.first + n])
  template instr(data, n: untyped): IrInstruction =
    fn.instructions[data.instructions.first + n]
  template output(item: untyped): int32 =
    item.results.first

  let pre = fn.blocks[entry]
  if pre.terminator.kind != JumpTerminator:
    return
  let
    initial = edge(pre, 0)
    h = int32(initial.target)
    header = fn.blocks[h]
  if h + 3 >= fn.blocks.len or
      not fn.matches(header, 1, BranchTerminator, [CompareOp]) or
      literals[arg(initial, 0)] != 0:
    return
  let
    index = header.parameters.first
    check = instr(header, 0)
    count = literals[arg(check, 1)]
    read = fn.blocks[h + 1]
    write = fn.blocks[h + 2]
    next = fn.blocks[h + 3]
  if fn.values[index].valueType != Int64Type or arg(check, 0) != index or
      check.comparison != LessComparison or count < CounterBlock or
      int32(edge(header, 0).target) != h + 1 or
      not fn.matches(read, 0, BranchTerminator, [OffsetAddressOp, LoadOp,
        ConvertOp, MultiplyOp, OffsetAddressOp, LoadOp, CompareOp]) or
      not fn.matches(write, 0, JumpTerminator, [ConvertOp, MultiplyOp,
        OffsetAddressOp, AddOp, StoreOp]) or
      not fn.matches(next, 0, JumpTerminator, [AddOp]) or
      int32(edge(read, 0).target) != h + 2 or int32(edge(read, 1).target) != h + 3 or
      int32(edge(write, 0).target) != h + 3 or int32(edge(next, 0).target) != h:
    return

  let
    pointer = instr(read, 0)
    key = instr(read, 1)
    table = arg(instr(read, 4), 0)
    load = instr(read, 5)
    guard = instr(read, 6)
    ceiling = literals[arg(guard, 1)]
    add = instr(write, 3)
    store = instr(write, 4)
    advance = instr(next, 0)
  template slot(part, i: untyped): bool =
    instr(part, i).conversion == ZeroExtendConversion and
      arg(instr(part, i), 0) == output(key) and
      fn.values[output(instr(part, i))].valueType == Int64Type and
      arg(instr(part, i + 1), 0) == output(instr(part, i)) and
      literals[arg(instr(part, i + 1), 1)] == 8 and
      arg(instr(part, i + 2), 0) == table and
      arg(instr(part, i + 2), 1) == output(instr(part, i + 1)) and
      instr(part, i + 2).offset == 0
  # The input pointer is the only local address computed before the table
  # access. Excluding it as the table base makes both bases loop invariant.
  if pointer.offset != 0 or arg(pointer, 1) != index or
      key.offset != 0 or arg(key, 0) != output(pointer) or
      fn.values[output(key)].valueType != UInt8Type or
      table == output(pointer) or not slot(read, 2) or not slot(write, 0) or
      load.offset != 0 or arg(load, 0) != output(instr(read, 4)) or
      fn.values[output(load)].valueType != Int64Type or
      guard.comparison != LessComparison or arg(guard, 0) != output(load) or
      ceiling < count or arg(add, 0) != output(load) or literals[arg(add, 1)] != 1 or
      store.offset != 0 or arg(store, 0) != output(instr(write, 2)) or
      arg(store, 1) != output(add) or arg(advance, 0) != index or
      literals[arg(advance, 1)] != 1 or arg(edge(next, 0), 0) != output(advance):
    return
  result = WasmCounters(index: index, source: arg(pointer, 0), table: table,
    count: count, ceiling: ceiling)

proc emitCounters*(code: var string, counters: WasmCounters,
    locations: seq[int], scratch, helper: int) {.raises: [].} =
  ## Check the table once, then let the original loop handle the tail or
  ## the whole input if a counter might saturate.
  let
    index = locations[counters.index]
    source = locations[counters.source]
    table = locations[counters.table]
    stop = counters.count - counters.count mod CounterBlock
  code.op(0x02) # block
  code.op(Empty)
  # The original program need not touch all 256 slots. Do not introduce
  # traps when an unused slot would lie past the end of memory.
  code.indexed(0x20, table)
  code.indexed(0x3f, 0) # memory.size in pages
  code.constant(16)
  code.op(0x86)
  code.constant(TableBytes)
  code.op(0x7d)
  code.op(0x56) # i64.gt_u
  code.indexed(0x0d, 0)
  # Each byte can increment one counter by one. Even if every key is
  # identical, starting at ceiling - stop leaves room for the whole prefix.
  code.constant(TableBytes)
  code.indexed(0x21, scratch)
  code.op(0x03) # loop
  code.op(Empty)
  code.indexed(0x20, table)
  code.indexed(0x20, scratch)
  code.constant(8)
  code.op(0x7d)
  code.indexed(0x22, scratch)
  code.op(0x7c)
  code.memory(0x29)
  code.constant(counters.ceiling - stop)
  code.op(0x55) # i64.gt_s
  code.indexed(0x0d, 1)
  code.indexed(0x20, scratch)
  code.op(0xa7)
  code.indexed(0x0d, 0)
  code.op(0x0b)

  code.op(0x03)
  code.op(Empty)
  code.indexed(0x20, source)
  code.indexed(0x20, index)
  code.op(0x7c)
  code.indexed(0x20, table)
  code.indexed(0x10, helper)
  code.indexed(0x20, index)
  code.constant(CounterBlock)
  code.op(0x7c)
  code.indexed(0x22, index)
  code.constant(stop)
  code.op(0x54) # i64.lt_u
  code.indexed(0x0d, 0)
  code.op(0x0b)
  code.op(0x0b)

proc counterBody*(): string {.raises: [].} =
  ## One direct-only leaf shared by all matched loops. Keep the hot updates
  ## small enough to optimize independently of the surrounding function.
  const
    group = 8
    source = 0
    table = 1
    index = 2
    scratch = 3
  var code: string
  # Keep all reads and writes in scalar order, even if the input aliases
  # the table or consecutive keys address the same slot.
  code.op(0x03)
  code.op(Empty)
  for lane in 0 ..< group:
    code.indexed(0x20, table)
    code.indexed(0x20, source)
    code.indexed(0x20, index)
    code.op(0x7c)
    code.memory(0x31, lane)
    code.constant(3)
    code.op(0x86)
    code.op(0x7c)
    code.indexed(0x22, scratch)
    code.indexed(0x20, scratch)
    code.memory(0x29)
    code.constant(1)
    code.op(0x7c)
    code.memory(0x37)
  code.indexed(0x20, index)
  code.constant(group)
  code.op(0x7c)
  code.indexed(0x22, index)
  code.constant(CounterBlock)
  code.op(0x54) # i64.lt_u
  code.indexed(0x0d, 0)
  code.op(0x0b)
  result = body(code, [I64, I64])
