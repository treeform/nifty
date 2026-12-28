import std/[algorithm, bitops], irs, irlifetimes, irorders

const
  MaxConflictBytes = 8 * 1024 * 1024
  DefaultIrFloatColors* = not defined(nimkeyNoIrFloatColors)
  DefaultAmdIrFloatColors* =
    defined(nimkeyAmdFloatColors) and DefaultIrFloatColors

type IrAllocation* = object
  registers*: seq[int32]
  ranges*: seq[IrLiveRange]
  spills*: int

proc floating*(kind: IrType): bool {.raises: [].} =
  ## Selects a distinct register file for binary32 and binary64 values.
  kind in {Float32Type, Float64Type, Float32x2Type}

proc preserved(mask: uint64, register: int): bool {.raises: [].} =
  ## Tests the target's explicit call-preserved register contract.
  register in 0 ..< 64 and (mask and (1'u64 shl register)) != 0

proc colorRegisters(function: IrFunction, analysis: IrLiveness,
    crossing: seq[bool], integers, floats: int,
    preservedIntegers, preservedFloats: uint64,
    fixedValues: openArray[bool], preferredRegisters: openArray[int32],
    graph: seq[uint64],
    floatingOnly = false, preferredPreservedFloats = 0'u64): IrAllocation =
  ## Colors exact conflicts while preferring incoming block argument locations.
  var
    allocation = IrAllocation(ranges: analysis.ranges,
      registers: newSeq[int32](function.values.len))
    degrees = newSeq[int](function.values.len)
    preferences = newSeq[seq[int]](function.values.len)
    order: seq[int]
    occupied = newSeq[bool](max(0, max(integers, floats)))
  for value in 0 ..< function.values.len:
    allocation.registers[value] = -1
    if analysis.ranges[value].first < 0 or
        (fixedValues.len > 0 and fixedValues[value]) or
        (floatingOnly and not function.values[value].valueType.floating()):
        continue
    order.add(value)
    for word in 0 ..< analysis.words:
      var bits = graph[value * analysis.words + word]
      while bits != 0:
        let other = word * 64 + countTrailingZeroBits(bits)
        if function.values[value].valueType.floating() ==
            function.values[other].valueType.floating():
          inc degrees[value]
        bits = bits and (bits - 1)
  for edge in function.edges:
    for i in 0 ..< int(edge.arguments.count):
      let
        source = int(int32(function.operands[int(edge.arguments.first) + i]))
        target = int(function.blocks[int32(edge.target)].parameters.first) + i
      preferences[source].add(target)
      preferences[target].add(source)
  order.sort(proc(a, b: int): int =
    ## Gives more constrained live values priority, with stable tie breaking.
    result = cmp(degrees[b], degrees[a])
    if result == 0:
      result = cmp(a, b))
  for value in order:
    let
      count = if function.values[value].valueType.floating(): floats
        else: integers
      mask = if function.values[value].valueType.floating(): preservedFloats
        else: preservedIntegers
      crossesCall = crossing[value]
    occupied.setLen(max(0, count))
    for used in occupied.mitems:
      used = false
    if crossesCall and mask == 0:
      continue
    if crossesCall:
      for register in 0 ..< occupied.len:
        occupied[register] = not preserved(mask, register)
    for word in 0 ..< analysis.words:
      var bits = graph[value * analysis.words + word]
      while bits != 0:
        let other = word * 64 + countTrailingZeroBits(bits)
        if function.values[value].valueType.floating() ==
            function.values[other].valueType.floating():
          let register = allocation.registers[other]
          if register >= 0:
            occupied[register] = true
        bits = bits and (bits - 1)
    if crossesCall and function.values[value].valueType.floating():
      for register in 0 ..< occupied.len:
        if preserved(preferredPreservedFloats, register) and
            not occupied[register]:
          allocation.registers[value] = int32(register)
          break
    if allocation.registers[value] < 0 and preferredRegisters.len > 0:
      let register = preferredRegisters[value]
      if register >= 0 and register < int32(count) and not occupied[register]:
        allocation.registers[value] = register
    for other in preferences[value]:
      if allocation.registers[value] >= 0:
        break
      let register = allocation.registers[other]
      if register >= 0 and not occupied[register]:
        allocation.registers[value] = register
        break
    if allocation.registers[value] < 0:
      for register in 0 ..< occupied.len:
        if not occupied[register]:
          allocation.registers[value] = int32(register)
          break
  for value in order:
    if allocation.registers[value] < 0:
      inc allocation.spills
  result = move(allocation)

proc spillCosts(function: IrFunction): seq[float64] =
  ## Estimates how often each value is read or written, weighting every loop
  ## level so values used in inner loops keep registers over outer ones.
  result = newSeq[float64](function.values.len)
  let depths = function.loopDepths()
  for owner, data in function.blocks:
    var weight = 1.0
    for level in 0 ..< min(6, int(depths[owner])):
      weight *= 8.0
    for value in data.parameters.indices:
      result[value] += weight
    for i in data.instructions.indices:
      for value in function.instructions[i].results.indices:
        result[value] += weight
      for j in function.instructions[i].arguments.indices:
        result[int32(function.operands[j])] += weight
    for j in data.terminator.arguments.indices:
      result[int32(function.operands[j])] += weight
    for edge in data.terminator.edges.indices:
      for j in function.edges[edge].arguments.indices:
        result[int32(function.operands[j])] += weight

proc cheaper(function: IrFunction, ranges: seq[IrLiveRange],
    costs: var seq[float64], a, b: int): bool =
  ## Orders eviction candidates: least use first, then the longest range.
  when not defined(nimkeyNoIrSpillWeights):
    if costs.len == 0:
      # Many functions never need to evict a register. Compute loop weights
      # only when a spill comparison actually needs them.
      costs = function.spillCosts()
      # A register is held for a whole range; compare use per position.
      for value in 0 ..< costs.len:
        if ranges[value].first >= 0:
          costs[value] = costs[value] / float64(ranges[value].last -
            ranges[value].first + 1)
  if costs.len > 0 and costs[a] != costs[b]:
    return costs[a] < costs[b]
  ranges[a].last > ranges[b].last

proc allocateRegisters*(function: IrFunction, analysis: IrLiveness, integers = 6,
    floats = 16, coalesce = false, preservedIntegers = 0'u64,
    preservedFloats = 0'u64,
    fixedValues: openArray[bool] = [],
    holes = not defined(nimkeyNoIrLiveHoles),
    affinity = not defined(nimkeyNoIrOperandAffinity),
    floatColors = DefaultIrFloatColors,
    preferredRegisters: openArray[int32] = [],
    preferredPreservedFloats = 0'u64,
    ignoreColdFloatCalls = false): IrAllocation =
  ## Allocates from liveness computed for this unchanged function.
  doAssert fixedValues.len == 0 or fixedValues.len == function.values.len
  doAssert preferredRegisters.len == 0 or
    preferredRegisters.len == function.values.len
  let crossing = liveAcrossCalls(function, analysis, ignoreColdFloatCalls)
  var
    allocation = IrAllocation(ranges: analysis.ranges)
    order: seq[tuple[first: int32, value: int]]
    active: seq[int]
  allocation.registers = newSeq[int32](function.values.len)
  for register in allocation.registers.mitems:
    register = -1
  for value, interval in analysis.ranges:
    if interval.first >= 0 and
        (fixedValues.len == 0 or not fixedValues[value]):
        order.add((interval.first, value))
  # Store the keys directly: a capturing comparator would copy the function
  # and its liveness tables into a closure environment.
  order.sort()
  if coalesce:
    return colorRegisters(function, analysis, crossing, integers, floats,
      preservedIntegers, preservedFloats, fixedValues, preferredRegisters,
      interference(function, analysis),
      preferredPreservedFloats = preferredPreservedFloats)
  let
    exact = holes and function.values.len <=
      MaxConflictBytes div sizeof(uint64) div max(1, analysis.words)
    # Linear allocation never considers fixed values. Coloring still counts
    # their edges when ordering nodes, so retain its original graph.
    graph = if not exact: @[]
      elif floatColors: interference(function, analysis)
      else: interference(function, analysis, fixedValues)
  var preferred = newSeq[int](function.values.len)
  for value in preferred.mitems:
    value = -1
  if affinity:
    for item in function.instructions:
      if item.results.count == 1 and item.arguments.count > 0:
        let source = int(function.operands[item.arguments.first])
        if function.values[source].valueType.floating() ==
            function.values[item.results.first].valueType.floating():
          preferred[item.results.first] = source
  var costs: seq[float64]
  template conflicts(a, b: int): bool =
    ## Falls back to intervals when exact conflicts exceed the memory bound.
    not exact or (graph[a * analysis.words + b div 64] and
      (1'u64 shl (b mod 64))) != 0
  var
    occupied = newSeq[bool](max(0, max(integers, floats)))
    owners = newSeq[int](occupied.len)
  for (_, value) in order:
    let
      interval = analysis.ranges[value]
      isFloat = function.values[value].valueType.floating()
      count = if isFloat: floats else: integers
      mask = if isFloat: preservedFloats else: preservedIntegers
      crossesCall = crossing[value]
    if floatColors and exact and isFloat:
      continue
    occupied.setLen(max(0, count))
    owners.setLen(occupied.len)
    for register in 0 ..< occupied.len:
      occupied[register] = false
      owners[register] = 0
    # Compact in place, preserving the scan order used to break spill ties.
    # The scratch arrays and active list retain their storage between values.
    var kept = 0
    for other in active:
      if analysis.ranges[other].last >= interval.first:
        active[kept] = other
        inc kept
        if function.values[other].valueType.floating() == isFloat and
            conflicts(value, other):
          occupied[allocation.registers[other]] = true
          inc owners[allocation.registers[other]]
    active.setLen(kept)
    if crossesCall and mask == 0:
      continue
    if crossesCall:
      for register in 0 ..< occupied.len:
        occupied[register] = occupied[register] or not preserved(mask, register)
    if crossesCall and isFloat:
      for register in 0 ..< occupied.len:
        if preserved(preferredPreservedFloats, register) and
            not occupied[register]:
          allocation.registers[value] = int32(register)
          break
    if allocation.registers[value] < 0 and preferredRegisters.len > 0:
      let register = preferredRegisters[value]
      if register >= 0 and register < int32(count) and not occupied[register]:
        allocation.registers[value] = register
    let source = preferred[value]
    # Prefer a dying input only after applying conflicts and call masks.
    # This assigns locations without aliasing distinct SSA values.
    if source >= 0 and allocation.registers[value] < 0:
      let register = allocation.registers[source]
      if register >= 0 and not occupied[register]:
        allocation.registers[value] = register
    if allocation.registers[value] < 0:
      for register in 0 ..< occupied.len:
        if not occupied[register]:
          allocation.registers[value] = int32(register)
          break
    if allocation.registers[value] < 0:
      var victim = -1
      for other in active:
        if function.values[other].valueType.floating() == isFloat and
            conflicts(value, other) and
            owners[allocation.registers[other]] == 1 and
            (not crossesCall or
            preserved(mask, int(allocation.registers[other]))) and
            cheaper(function, analysis.ranges, costs, other, value) and
            (victim < 0 or cheaper(function, analysis.ranges, costs, other, victim)):
          victim = other
      if victim >= 0:
        allocation.registers[value] = allocation.registers[victim]
        allocation.registers[victim] = -1
        active.delete(active.find(victim))
    if allocation.registers[value] >= 0:
      active.add(value)
  if floatColors and exact:
    let colored = colorRegisters(
      function,
      analysis,
      crossing,
      integers,
      floats,
      preservedIntegers,
      preservedFloats,
      fixedValues,
      preferredRegisters,
      graph,
      floatingOnly = true,
      preferredPreservedFloats = preferredPreservedFloats
    )
    for (_, value) in order:
      if function.values[value].valueType.floating():
        allocation.registers[value] = colored.registers[value]
  for (_, value) in order:
    if allocation.registers[value] < 0:
      inc allocation.spills
  result = move(allocation)

proc allocateRegisters*(function: IrFunction, integers = 6,
    floats = 16, coalesce = false, preservedIntegers = 0'u64,
    preservedFloats = 0'u64,
    fixedValues: openArray[bool] = [],
    holes = not defined(nimkeyNoIrLiveHoles),
    affinity = not defined(nimkeyNoIrOperandAffinity),
    floatColors = DefaultIrFloatColors,
    preferredRegisters: openArray[int32] = [],
    preferredPreservedFloats = 0'u64,
    ignoreColdFloatCalls = false): IrAllocation =
  ## Computes liveness when the caller does not already need it.
  allocateRegisters(function, analyzeLiveness(function), integers, floats,
    coalesce, preservedIntegers, preservedFloats, fixedValues, holes, affinity,
    floatColors, preferredRegisters, preferredPreservedFloats,
    ignoreColdFloatCalls)

proc dumpAllocation*(function: IrFunction): string =
  ## Prints the actual abstract register assignments before target mapping.
  let allocation = allocateRegisters(function, coalesce = true)
  for value, register in allocation.registers:
    if allocation.ranges[value].first < 0:
      continue
    result.add("r" & $value & ": ")
    if register < 0:
      result.add("spill")
    else:
      result.add(if function.values[value].valueType.floating(): "fp" else: "gp")
      result.add($register)
    result.add("\n")
