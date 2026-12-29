import std/tables, irs, irchecks, irdominators

const Integers = {Int8Type, UInt8Type, Int16Type, UInt16Type,
  Int32Type, UInt32Type, Int64Type, UInt64Type}

type Sum = object
  valid: bool
  constant: uint64
  count: int
  values: array[4, int32]
  factors: array[4, uint64]

proc add(sum: var Sum, value: int32, factor, mask: uint64): bool =
  ## Keeps a bounded, sorted modular sum, cancelling equal terms.
  let factor = factor and mask
  if factor == 0: return true
  var i = 0
  while i < sum.count and sum.values[i] < value: inc i
  if i < sum.count and sum.values[i] == value:
    sum.factors[i] = (sum.factors[i] + factor) and mask
    if sum.factors[i] == 0:
      for j in i ..< sum.count - 1:
        sum.values[j] = sum.values[j + 1]
        sum.factors[j] = sum.factors[j + 1]
      dec sum.count
      sum.values[sum.count] = 0
      sum.factors[sum.count] = 0
    return true
  if sum.count == sum.values.len: return false
  for j in countdown(sum.count, i + 1):
    sum.values[j] = sum.values[j - 1]
    sum.factors[j] = sum.factors[j - 1]
  sum.values[i] = value
  sum.factors[i] = factor
  inc sum.count
  true

proc maskedParameterAliases*(function: IrFunction): seq[ValueId] =
  ## Replaces joins only when every incoming value has the same demanded bits.
  ## All other uses retain their original full-width values and computations.
  var present = false
  for item in function.instructions:
    if item.op == AndOp: present = true
  if not present or function.blocks.len < 2: return
  # The recursive proof is synchronous and must not capture a function copy.
  let input = unsafeAddr function
  var
    definitions = newSeq[int](function.values.len)
    owners = newSeq[int](function.values.len)
    incoming = newSeq[seq[int32]](function.values.len)
    demanded = newSeq[int](function.values.len)
    pending: seq[int32]
  for i in 0 ..< definitions.len:
    definitions[i] = -1
    owners[i] = -1
  for owner, data in function.blocks:
    for value in data.parameters.indices: owners[value] = owner
    for index in data.instructions.indices:
      for value in function.instructions[index].results.indices:
        definitions[value] = index
        owners[value] = owner
    for value in data.terminator.results.indices: owners[value] = owner
    for edgeIndex in data.terminator.edges.indices:
      let edge = function.edges[edgeIndex]
      let parameters = function.blocks[int32(edge.target)].parameters
      for i in 0 ..< edge.arguments.count:
        incoming[parameters.first + i].add(
          int32(function.operands[edge.arguments.first + i]))

  proc width(value: int32): int =
    ## Non-integer values are never substituted or interpreted algebraically.
    let kind = input[].values[value].valueType
    if kind in Integers: int(byteCount(kind, 8)) * 8 else: 64

  proc demand(value: int32, bits: int) =
    let needed = min(width(value), bits)
    if needed > demanded[value]:
      demanded[value] = needed
      pending.add(value)

  proc transparent(item: IrInstruction): bool =
    if item.volatile or item.results.count != 1 or
        input[].values[item.results.first].valueType notin Integers:
      return false
    case item.op
    of ConstantOp, AddOp, SubtractOp, MultiplyOp, NegateOp,
        AndOp, OrOp, XorOp, NotOp: true
    of ConvertOp:
      let source = int32(input[].operands[item.arguments.first])
      item.conversion in {BitcastConversion, TruncateConversion,
        SignExtendConversion, ZeroExtendConversion} and
        input[].values[source].valueType in Integers
    else: false

  # Seed every non-transparent consumer, including calls, stores, comparisons,
  # return values and branch conditions. Propagate only through integer work.
  for data in function.blocks:
    for index in data.instructions.indices:
      let item = function.instructions[index]
      if not transparent(item):
        for i in item.arguments.indices:
          let value = int32(function.operands[i])
          demand(value, width(value))
    for i in data.terminator.arguments.indices:
      let value = int32(function.operands[i])
      demand(value, width(value))
  var cursor = 0
  while cursor < pending.len:
    let value = pending[cursor]
    inc cursor
    let bits = demanded[value]
    for source in incoming[value]: demand(source, bits)
    let definition = definitions[value]
    if definition < 0: continue
    let item = function.instructions[definition]
    if not transparent(item): continue
    for i in item.arguments.indices:
      var needed = bits
      if item.op == AndOp and item.arguments.count == 2:
        let other = int32(function.operands[item.arguments.first +
          1 - (int32(i) - item.arguments.first)])
        let otherDefinition = definitions[other]
        if otherDefinition >= 0 and
            function.instructions[otherDefinition].op == ConstantOp:
          var mask = function.instructions[otherDefinition].bits
          var size = 0
          while mask != 0:
            inc size
            mask = mask shr 1
          needed = min(needed, size)
      demand(int32(function.operands[i]), needed)

  var candidates: seq[int32]
  for owner in 1 ..< function.blocks.len:
    for value in function.blocks[owner].parameters.indices:
      if demanded[value] > 0 and demanded[value] < width(int32(value)) and
          function.values[value].valueType in Integers:
        candidates.add(int32(value))
  if candidates.len == 0: return
  let tree = function.dominance()
  var
    memo: Table[tuple[value: int32, bits: int], Sum]
    active = newSeq[bool](function.values.len)
    fuel: int

  proc describe(value: int32, bits: int, depth = 0): Sum =
    ## Proves bounded affine equalities modulo 2^bits. Unknown work is an atom.
    let mask = (1'u64 shl bits) - 1
    result = Sum(valid: true)
    discard result.add(value, 1, mask)
    if active[value]: return Sum()
    if depth >= 32 or fuel == 0: return
    dec fuel
    let key = (value, bits)
    if key in memo: return memo.getOrDefault(key)
    if input[].values[value].valueType notin Integers or width(value) < bits:
      return
    active[value] = true
    defer: active[value] = false
    var candidate: Sum
    if incoming[value].len > 0:
      candidate = describe(incoming[value][0], bits, depth + 1)
      for i in 1 ..< incoming[value].len:
        if candidate != describe(incoming[value][i], bits, depth + 1):
          candidate.valid = false
          break
    elif definitions[value] >= 0:
      let item = input[].instructions[definitions[value]]
      if not item.volatile and item.op == ConstantOp:
        candidate = Sum(valid: true, constant: item.bits and mask)
      elif transparent(item) and item.arguments.count > 0:
        let a = int32(input[].operands[item.arguments.first])
        if width(a) >= bits:
          let left = describe(a, bits, depth + 1)
          if item.op == ConvertOp:
            candidate = left
          elif item.op == NegateOp and left.valid:
            candidate = Sum(valid: true, constant: (0'u64 - left.constant) and mask)
            for i in 0 ..< left.count:
              discard candidate.add(left.values[i], 0'u64 - left.factors[i], mask)
          elif item.arguments.count == 2:
            let b = int32(input[].operands[item.arguments.first + 1])
            if width(b) >= bits:
              let right = describe(b, bits, depth + 1)
              if left.valid and right.valid:
                case item.op
                of AddOp, SubtractOp:
                  let scale = if item.op == SubtractOp: uint64.high else: 1'u64
                  candidate = left
                  candidate.constant = (left.constant + right.constant * scale) and mask
                  for i in 0 ..< right.count:
                    if not candidate.add(right.values[i], right.factors[i] * scale, mask):
                      candidate.valid = false
                      break
                of MultiplyOp:
                  if left.count == 0 or right.count == 0:
                    let source = if left.count == 0: right else: left
                    let scale = if left.count == 0: left.constant else: right.constant
                    candidate = Sum(valid: true, constant: (source.constant * scale) and mask)
                    for i in 0 ..< source.count:
                      discard candidate.add(source.values[i], source.factors[i] * scale, mask)
                of AndOp:
                  if left.count == 0 and left.constant == mask: candidate = right
                  elif right.count == 0 and right.constant == mask: candidate = left
                else: discard
    if candidate.valid: result = candidate
    memo[key] = result

  for value in candidates:
    let owner = owners[value]
    if tree.parents[owner] < 0: continue
    let bits = demanded[value]
    fuel = 256
    let sum = describe(value, bits)
    if not sum.valid or sum.count != 1 or sum.constant != 0 or
        sum.factors[0] != 1: continue
    let replacement = sum.values[0]
    let ancestor = owners[replacement]
    if replacement == value or ancestor < 0 or ancestor == owner or
        function.values[replacement] != function.values[value]: continue
    var parent = tree.parents[owner]
    while parent != ancestor and parent != 0: parent = tree.parents[parent]
    if parent != ancestor: continue
    if result.len == 0:
      result = newSeq[ValueId](function.values.len)
      for i in 0 ..< result.len: result[i] = ValueId(i)
    result[value] = ValueId(replacement)
