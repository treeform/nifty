## Plans AMD64 memory operands that absorb an address calculation.
import irs

type AmdMemoryPlan* = object
  folded*: seq[bool]
  ## Marks address and scaling values that emit no instruction of their own.
  bases*, indices*: seq[int32]
  ## Names the operands of each folded access; an index of -1 means unfolded.
  scales*: seq[int8]
  displacements*: seq[int64]

proc wide(kind: IrType): bool {.raises: [].} =
  ## Selects values that occupy a full register without normalization.
  kind in {Int64Type, UInt64Type, AddressType}

proc adjoinAddresses*(function: var IrFunction) {.raises: [].} =
  ## Moves each single-use indexed address, and a single-use scaling of its
  ## index, directly before the access that consumes it. The moved values are
  ## pure, so only the lifetimes of their inputs change; register allocation
  ## then sees those inputs live up to the access.
  var
    uses = newSeq[int32](function.values.len)
    definitions = newSeq[int32](function.values.len)
  for definition in definitions.mitems:
    definition = -1
  proc observe(function: IrFunction, uses: var seq[int32], span: Span) =
    for i in span.indices:
      inc uses[int32(function.operands[i])]
  for data in function.blocks:
    for i in data.instructions.indices:
      function.observe(uses, function.instructions[i].arguments)
      if function.instructions[i].results.count == 1:
        definitions[function.instructions[i].results.first] = int32(i)
    function.observe(uses, data.terminator.arguments)
    for edge in data.terminator.edges.indices:
      function.observe(uses, function.edges[edge].arguments)
  var
    delayed = newSeq[bool](function.instructions.len)
    before = newSeq[seq[int32]](function.instructions.len)
    changed = false
  for data in function.blocks:
    let
      first = int(data.instructions.first)
      last = first + int(data.instructions.count)
    for i in first ..< last:
      let item = function.instructions[i]
      if item.op notin {LoadOp, StoreOp} or item.volatile:
        continue
      let
        address = int32(function.operands[item.arguments.first])
        source = int(definitions[address])
      if source < first or source >= i or uses[address] != 1 or
          function.instructions[source].op != OffsetAddressOp or
          delayed[source]:
        continue
      let
        index = int32(function.operands[
          function.instructions[source].arguments.first + 1])
        scaling = int(definitions[index])
      var moved: seq[int32]
      if scaling >= first and scaling < source and uses[index] == 1 and
          not delayed[scaling] and
          function.instructions[scaling].op in {MultiplyOp, ShiftLeftOp} and
          function.values[index].valueType.wide():
        moved.add(int32(scaling))
      moved.add(int32(source))
      # Values already adjacent to the access stay where they are.
      var adjacent = true
      for offset, position in moved:
        if int(position) != i - moved.len + offset:
          adjacent = false
      if adjacent:
        continue
      for position in moved:
        delayed[position] = true
      before[i] = moved
      changed = true
  if not changed:
    return
  var instructions = newSeqOfCap[IrInstruction](function.instructions.len)
  for data in function.blocks.mitems:
    let start = instructions.len
    for i in data.instructions.indices:
      if delayed[i]:
        continue
      for position in before[i]:
        instructions.add(function.instructions[position])
      instructions.add(function.instructions[i])
    data.instructions = Span(first: int32(start),
      count: int32(instructions.len - start))
  function.instructions = move(instructions)

proc memoryOperands*(function: IrFunction,
    unavailable: openArray[bool]): AmdMemoryPlan {.raises: [].} =
  ## Folds an indexed address into the integer load or store that follows it.
  ## Folded values must be adjacent to their access, so no emitted instruction
  ## can reuse the registers of their inputs before the access reads them.
  result.folded = newSeq[bool](function.values.len)
  result.bases = newSeq[int32](function.instructions.len)
  result.indices = newSeq[int32](function.instructions.len)
  result.scales = newSeq[int8](function.instructions.len)
  result.displacements = newSeq[int64](function.instructions.len)
  for index in result.indices.mitems:
    index = -1
  var
    uses = newSeq[int32](function.values.len)
    known = newSeq[bool](function.values.len)
    literals = newSeq[uint64](function.values.len)
  proc observe(function: IrFunction, uses: var seq[int32], span: Span) =
    for i in span.indices:
      inc uses[int32(function.operands[i])]
  for data in function.blocks:
    for i in data.instructions.indices:
      let item = function.instructions[i]
      function.observe(uses, item.arguments)
      if item.op == ConstantOp and item.results.count == 1 and
          function.values[item.results.first].valueType in
            {Int64Type, UInt64Type}:
        known[item.results.first] = true
        literals[item.results.first] = item.bits
    function.observe(uses, data.terminator.arguments)
    for edge in data.terminator.edges.indices:
      function.observe(uses, function.edges[edge].arguments)
  for data in function.blocks:
    let first = int(data.instructions.first)
    for i in data.instructions.indices:
      let item = function.instructions[i]
      if item.op notin {LoadOp, StoreOp} or item.volatile or i == first:
        continue
      let kind = if item.op == LoadOp:
          function.values[item.results.first].valueType
        else: function.values[int32(function.operands[
          item.arguments.first + 1])].valueType
      if kind in {Float32Type, Float64Type, Float32x2Type}:
        continue
      let
        address = int32(function.operands[item.arguments.first])
        source = function.instructions[i - 1]
      if source.op != OffsetAddressOp or source.results.count != 1 or
          source.results.first != address or uses[address] != 1 or
          unavailable[address]:
        continue
      let displacement = cast[int64](cast[uint64](source.offset) +
        cast[uint64](item.offset))
      # Wrapped sums would not describe the address the IR computes.
      if source.offset < int32.low or source.offset > int32.high or
          item.offset < int32.low or item.offset > int32.high or
          displacement < int32.low or displacement > int32.high:
        continue
      let base = int32(function.operands[source.arguments.first])
      var
        index = int32(function.operands[source.arguments.first + 1])
        scale = 1'i8
      if unavailable[base] or unavailable[index] or
          not function.values[index].valueType.wide():
        continue
      if i - 2 >= first and uses[index] == 1:
        let scaling = function.instructions[i - 2]
        if scaling.results.count == 1 and scaling.results.first == index and
            scaling.arguments.count == 2:
          let
            left = int32(function.operands[scaling.arguments.first])
            right = int32(function.operands[scaling.arguments.first + 1])
          var
            factor = 0'u64
            scaled = -1'i32
          if scaling.op == MultiplyOp:
            if known[right]:
              factor = literals[right]
              scaled = left
            elif known[left]:
              factor = literals[left]
              scaled = right
          elif scaling.op == ShiftLeftOp and known[right] and
              literals[right] <= 3:
            factor = 1'u64 shl literals[right]
            scaled = left
          if factor in [2'u64, 4, 8] and scaled >= 0 and
              not unavailable[scaled] and
              function.values[scaled].valueType.wide():
            result.folded[index] = true
            index = scaled
            scale = int8(factor)
      result.folded[address] = true
      result.bases[i] = base
      result.indices[i] = index
      result.scales[i] = scale
      result.displacements[i] = displacement
