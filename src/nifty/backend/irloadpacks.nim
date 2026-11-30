import irs

type BytePack = object
  valid: bool
  lanes: uint16
  loads: array[8, int]
  nodes: seq[int]

proc packByteLoads*(function: var IrFunction, pointerBytes: int32): bool =
  ## Coalesces exact little-endian byte packs without expanding their span.
  if pointerBytes != 8:
    return false
  let old = function
  var
    definitions = newSeq[int](old.values.len)
    owners = newSeq[int](old.instructions.len)
    uses = newSeq[int](old.values.len)
    keep = newSeq[bool](old.instructions.len)
  for definition in definitions.mitems:
    definition = -1
  for selected in keep.mitems:
    selected = true
  for owner, data in old.blocks:
    for index in data.instructions.indices:
      owners[index] = owner
      let item = old.instructions[index]
      if item.results.count == 1:
        definitions[item.results.first] = index
      for argument in item.arguments.indices:
        inc uses[int32(old.operands[argument])]
    for argument in data.terminator.arguments.indices:
      inc uses[int32(old.operands[argument])]
    for index in data.terminator.edges.indices:
      for argument in old.edges[index].arguments.indices:
        inc uses[int32(old.operands[argument])]

  proc constant(value: int32, bits: var uint64): bool =
    ## Reads a scalar integer constant without depending on its SSA position.
    let index = definitions[value]
    if index >= 0 and old.instructions[index].op == ConstantOp:
      bits = old.instructions[index].bits
      return true

  proc describe(value: int32, owner, shift, depth: int): BytePack =
    ## Collects disjoint bytes from a single-use, nontrapping arithmetic tree.
    let index = definitions[value]
    if index < 0 or not keep[index] or owners[index] != owner or
      shift < 0 or shift > 56 or shift mod 8 != 0 or depth > 32:
        return
    let item = old.instructions[index]
    if item.volatile:
      return
    if item.op == LoadOp and old.values[value].valueType == UInt8Type:
      let address = int32(old.operands[item.arguments.first])
      if old.values[address] != IrValue(valueType: AddressType):
        return
      result.valid = true
      result.lanes = 1'u16 shl (shift div 8)
      result.loads[shift div 8] = index
      result.nodes.add(index)
      return
    if old.values[value].valueType notin {Int64Type, UInt64Type}:
      return
    if item.op == ConvertOp and item.conversion == ZeroExtendConversion:
      result = describe(int32(old.operands[item.arguments.first]),
        owner, shift, depth + 1)
    elif item.op in {AddOp, OrOp, XorOp}:
      let
        left = describe(int32(old.operands[item.arguments.first]),
          owner, shift, depth + 1)
        right = describe(int32(old.operands[item.arguments.first + 1]),
          owner, shift, depth + 1)
      if not left.valid or not right.valid or
        (left.lanes and right.lanes) != 0:
          return
      result = left
      result.lanes = left.lanes or right.lanes
      for lane in 0 ..< 8:
        if (right.lanes and (1'u16 shl lane)) != 0:
          result.loads[lane] = right.loads[lane]
      result.nodes.add(right.nodes)
    elif item.op in {MultiplyOp, ShiftLeftOp}:
      var
        input = int32(old.operands[item.arguments.first])
        factor = 0'u64
        amount = 0
      if not constant(int32(old.operands[item.arguments.first + 1]), factor):
        if item.op != MultiplyOp or not constant(input, factor):
          return
        input = int32(old.operands[item.arguments.first + 1])
      if item.op == ShiftLeftOp:
        if factor > 56:
          return
        amount = int(factor)
      else:
        if factor == 0 or (factor and (factor - 1)) != 0:
          return
        while factor > 1:
          factor = factor shr 1
          inc amount
      result = describe(input, owner, shift + amount, depth + 1)
    if result.valid:
      result.nodes.add(index)

  for owner, data in old.blocks:
    for index in countdown(int(data.instructions.first +
        data.instructions.count) - 1, int(data.instructions.first)):
      let item = old.instructions[index]
      if not keep[index] or item.op notin {AddOp, OrOp, XorOp} or
        item.results.count != 1:
          continue
      let pack = describe(item.results.first, owner, 0, 0)
      let width =
        case pack.lanes
        of 3: 2
        of 15: 4
        of 255: 8
        else: 0
      if not pack.valid or width == 0:
        continue
      let
        first = old.instructions[pack.loads[0]]
        base = old.operands[first.arguments.first]
      var
        valid = first.offset <= high(int64) - int64(width - 1)
        earliest = index
        selected = newSeq[bool](old.instructions.len)
      for node in pack.nodes:
        selected[node] = true
        earliest = min(earliest, node)
        if node != index and uses[old.instructions[node].results.first] != 1:
          valid = false
      for lane in 0 ..< width:
        let load = old.instructions[pack.loads[lane]]
        if int32(old.operands[load.arguments.first]) != int32(base) or
          load.offset != first.offset +% int64(lane):
            valid = false
      if not valid:
        continue
      for position in earliest ..< index:
        let pending = old.instructions[position]
        if pending.volatile or (not selected[position] and pending.op notin {
          ConstantOp, AddOp, SubtractOp, MultiplyOp, MultiplyHighOp,
          NegateOp, AndOp, OrOp, XorOp, NotOp, ShiftLeftOp, ShiftRightOp,
          ArithmeticRightOp, CompareOp, SelectOp, ConvertOp,
          SlotAddressOp, GlobalAddressOp, OffsetAddressOp, FieldAddressOp,
          FrameSizeOp}):
            valid = false
        if pending.op == ConvertOp and
          pending.conversion == FloatIntegerConversion:
            valid = false
      if not valid:
        continue
      let
        loadIndex = pack.loads[0]
        loaded = old.instructions[loadIndex].results.first
      # Keep the first byte's address and alignment, and read only proven bytes.
      function.values[loaded].valueType =
        case width
        of 2: UInt16Type
        of 4: UInt32Type
        else: UInt64Type
      for node in pack.nodes:
        if node != index and node != loadIndex:
          keep[node] = false
      function.instructions[index] = IrInstruction(op: ConvertOp,
        conversion: if width == 8: BitcastConversion else: ZeroExtendConversion,
        results: item.results, location: item.location,
        arguments: Span(first: int32(function.operands.len), count: 1))
      function.operands.add(ValueId(loaded))
      result = true
  if result:
    var instructions: seq[IrInstruction]
    for owner, data in old.blocks:
      let first = int32(instructions.len)
      for index in data.instructions.indices:
        if keep[index]:
          instructions.add(function.instructions[index])
      function.blocks[owner].instructions = Span(first: first,
        count: int32(instructions.len) - first)
    function.instructions = move(instructions)
    let previous = function.operands
    var operands: seq[ValueId]
    proc copyArguments(span: var Span) =
      ## Drops stale operand-pool references to removed packing definitions.
      let original = span
      span.first = int32(operands.len)
      for position in original.indices:
        operands.add(previous[position])
    for item in function.instructions.mitems:
      copyArguments(item.arguments)
    var copied = newSeq[bool](function.edges.len)
    for data in function.blocks.mitems:
      copyArguments(data.terminator.arguments)
      for index in data.terminator.edges.indices:
        if not copied[index]:
          copyArguments(function.edges[index].arguments)
          copied[index] = true
    function.operands = move(operands)
