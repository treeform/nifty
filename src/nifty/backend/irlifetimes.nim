import std/[bitops, strutils], irs

type
  IrLiveRange* = object
    first*: int32
    last*: int32

  IrLiveness* = object
    words*: int
    liveIn*: seq[uint64]
    liveOut*: seq[uint64]
    starts*: seq[int32]
    ends*: seq[int32]
    ranges*: seq[IrLiveRange]

proc contains*(analysis: IrLiveness, owner: int, value: ValueId,
    outgoing = false): bool =
  ## Tests a value in a block boundary set without allocating a collection.
  let
    index = owner * analysis.words + int(int32(value)) div 64
    bit = 1'u64 shl (int32(value) mod 64)
  if outgoing:
    (analysis.liveOut[index] and bit) != 0
  else:
    (analysis.liveIn[index] and bit) != 0

proc analyzeLiveness*(function: IrFunction): IrLiveness =
  ## Computes fixed-point CFG liveness and conservative linear SSA intervals.
  var analysis: IrLiveness
  analysis.words = (function.values.len + 63) div 64
  let size = analysis.words * function.blocks.len
  var
    definitions = newSeq[uint64](size)
    position = 0'i32
  analysis.liveIn = newSeq[uint64](size)
  analysis.liveOut = newSeq[uint64](size)
  analysis.ranges = newSeq[IrLiveRange](function.values.len)
  for item in analysis.ranges.mitems:
    item.first = -1
    item.last = -1
  # Expand local traversals without capturing and copying the IR function.
  template define(span: Span, owner: int, position: int32) =
    ## Marks definitions before computing upwards-exposed uses.
    for i in span.indices:
      let index = owner * analysis.words + i div 64
      definitions[index] = definitions[index] or (1'u64 shl (i mod 64))
  template use(span: Span, owner: int) =
    ## Collects local reads not already supplied by a definition in this block.
    for i in span.indices:
      let
        value = int(int32(function.operands[i]))
        index = owner * analysis.words + value div 64
        bit = 1'u64 shl (value mod 64)
      if (definitions[index] and bit) == 0:
        analysis.liveIn[index] = analysis.liveIn[index] or bit
  for owner, data in function.blocks:
    analysis.starts.add(position)
    define(data.parameters, owner, position)
    for i in data.instructions.indices:
      use(function.instructions[i].arguments, owner)
      define(function.instructions[i].results, owner, position)
      position += 2
    use(data.terminator.arguments, owner)
    define(data.terminator.results, owner, position)
    for i in data.terminator.edges.indices:
      use(function.edges[i].arguments, owner)
    position += 2
    analysis.ends.add(position)
    inc position
  let count = function.blocks.len
  var predecessors = newSeq[seq[int]](count)
  for owner, data in function.blocks:
    for i in data.terminator.edges.indices:
      predecessors[int32(function.edges[i].target)].add(owner)
  # Seed local uses, then propagate only changed words to predecessors.
  # Live sets only grow, so each update can accumulate a successor directly;
  # unchanged words and the other successors need not be scanned again.
  var
    queued = newSeq[bool](size)
    pending: seq[int]
  for index, bits in analysis.liveIn:
    if bits != 0:
      pending.add(index)
      queued[index] = true
  while pending.len > 0:
    let
      index = pending.pop()
      owner = index div analysis.words
      word = index mod analysis.words
      incoming = analysis.liveIn[index]
    queued[index] = false
    for predecessor in predecessors[owner]:
      let previous = predecessor * analysis.words + word
      let outgoing = analysis.liveOut[previous] or incoming
      if outgoing != analysis.liveOut[previous]:
        analysis.liveOut[previous] = outgoing
        let live = analysis.liveIn[previous] or
          (incoming and not definitions[previous])
        if live != analysis.liveIn[previous]:
          analysis.liveIn[previous] = live
          if not queued[previous]:
            queued[previous] = true
            pending.add(previous)
  template touch(value: int, position: int32) =
    ## Extends a value across every program point where it must survive.
    let old = analysis.ranges[value]
    analysis.ranges[value].first = if old.first < 0: position
      else: min(old.first, position)
    analysis.ranges[value].last = max(old.last, position)
  template touchOperands(span: Span, position: int32) =
    ## Extends intervals through instruction, terminator, and edge reads.
    for i in span.indices:
      touch(int(int32(function.operands[i])), position)
  for owner, data in function.blocks:
    let start = analysis.starts[owner]
    for word in 0 ..< analysis.words:
      let index = owner * analysis.words + word
      var incoming = analysis.liveIn[index]
      var outgoing = analysis.liveOut[index]
      while incoming != 0:
        touch(word * 64 + countTrailingZeroBits(incoming), start)
        incoming = incoming and (incoming - 1)
      while outgoing != 0:
        touch(word * 64 + countTrailingZeroBits(outgoing), analysis.ends[owner])
        outgoing = outgoing and (outgoing - 1)
    for value in data.parameters.indices:
      touch(value, start)
    var cursor = start + 1
    for i in data.instructions.indices:
      touchOperands(function.instructions[i].arguments, cursor)
      for value in function.instructions[i].results.indices:
        touch(value, cursor + 1)
      cursor += 2
    touchOperands(data.terminator.arguments, cursor)
    for value in data.terminator.results.indices:
      touch(value, cursor + 1)
    for i in data.terminator.edges.indices:
      touchOperands(function.edges[i].arguments, cursor + 1)
  result = move(analysis)

proc dumpLiveness*(function: IrFunction): string =
  ## Prints real block boundary sets and linear ranges for allocation review.
  let analysis = analyzeLiveness(function)
  for owner in 0 ..< function.blocks.len:
    result.add("b" & $owner & ":")
    for outgoing in [false, true]:
      result.add(if outgoing: " out [" else: " in [")
      var values: seq[string]
      for value in 0 ..< function.values.len:
        if analysis.contains(owner, ValueId(value), outgoing):
          values.add("r" & $value)
      result.add(values.join(", ") & "]")
    result.add("\n")
  for value, interval in analysis.ranges:
    if interval.first >= 0:
      result.add("r" & $value & ": " & $interval.first & " .. " &
        $interval.last & "\n")

proc hasInstructionCall(function: IrFunction, data: IrBlock): bool =
  ## Call-free blocks cannot contribute instruction-level call crossings.
  for i in data.instructions.indices:
    if function.instructions[i].op in {CallOp, HostCallOp, IndirectCallOp}:
      return true

proc liveAcrossCalls*(function: IrFunction, analysis: IrLiveness,
    ignoreColdFloatCalls = false): seq[bool] =
  ## Finds payloads needed after a call on an actual control-flow path.
  var crossing = newSeq[bool](function.values.len)
  var live = newSeq[uint64](analysis.words)
  for owner, data in function.blocks:
    if data.terminator.kind notin {InvokeTerminator, InvokeHostTerminator} and
        not function.hasInstructionCall(data):
      continue
    for word in 0 ..< analysis.words:
      live[word] = analysis.liveOut[owner * analysis.words + word]
    template reads(span: Span) =
      ## Adds operands only after recording the values that survive a call.
      for i in span.indices:
        let value = int32(function.operands[i])
        live[value div 64] = live[value div 64] or (1'u64 shl (value mod 64))
    template kills(span: Span) =
      ## Excludes values produced by the current instruction or invoke.
      for value in span.indices:
        live[value div 64] = live[value div 64] and
          not (1'u64 shl (value mod 64))
    template record(cold = false) =
      ## Accumulates live-through values across all calls in this function.
      for word, active in live:
        var bits = active
        while bits != 0:
          let value = word * 64 + countTrailingZeroBits(bits)
          if not (cold and ignoreColdFloatCalls and
              function.values[value].valueType in
                {Float32Type, Float64Type, Float32x2Type}):
            crossing[value] = true
          bits = bits and (bits - 1)
    for i in data.terminator.edges.indices:
      reads(function.edges[i].arguments)
    kills(data.terminator.results)
    if data.terminator.kind in {InvokeTerminator, InvokeHostTerminator}:
      record()
    reads(data.terminator.arguments)
    for i in countdown(int(data.instructions.first + data.instructions.count) - 1,
        int(data.instructions.first)):
      let item = function.instructions[i]
      kills(item.results)
      if item.op in {CallOp, HostCallOp, IndirectCallOp}:
        record(item.cold)
      reads(item.arguments)
  result = move(crossing)

proc liveThroughCalls*(function: IrFunction,
    analysis: IrLiveness): seq[seq[ValueId]] =
  ## Lists exact live-through payloads at each ordinary call instruction.
  result = newSeq[seq[ValueId]](function.instructions.len)
  var live = newSeq[uint64](analysis.words)
  for owner, data in function.blocks:
    if not function.hasInstructionCall(data):
      continue
    for word in 0 ..< analysis.words:
      live[word] = analysis.liveOut[owner * analysis.words + word]
    template reads(span: Span) =
      ## Adds local reads to the backwards control-flow live set.
      for i in span.indices:
        let value = int32(function.operands[i])
        live[value div 64] = live[value div 64] or
          (1'u64 shl (value mod 64))
    template kills(span: Span) =
      ## Excludes results which do not exist before the current instruction.
      for value in span.indices:
        live[value div 64] = live[value div 64] and
          not (1'u64 shl (value mod 64))
    for i in data.terminator.edges.indices:
      reads(function.edges[i].arguments)
    kills(data.terminator.results)
    reads(data.terminator.arguments)
    for i in countdown(int(data.instructions.first + data.instructions.count) - 1,
        int(data.instructions.first)):
      let item = function.instructions[i]
      kills(item.results)
      if item.op in {CallOp, HostCallOp, IndirectCallOp}:
        for word, active in live:
          var bits = active
          while bits != 0:
            result[i].add(ValueId(word * 64 + countTrailingZeroBits(bits)))
            bits = bits and (bits - 1)
      reads(item.arguments)

proc interference*(function: IrFunction, analysis: IrLiveness,
    excluded: openArray[bool] = []): seq[uint64] =
  ## Builds exact SSA conflicts, optionally omitting values needing no register.
  doAssert excluded.len == 0 or excluded.len == function.values.len
  let
    count = function.values.len
    words = analysis.words
  var allowed = newSeq[uint64](words)
  for word in allowed.mitems: word = not 0'u64
  for value, skip in excluded:
    if skip:
      allowed[value div 64] = allowed[value div 64] and
        not (1'u64 shl (value mod 64))
  var graph = newSeq[uint64](count * words)
  template connect(a, b: int) =
    ## Records a symmetric conflict between simultaneously occupied values.
    if a != b and (allowed[b div 64] and (1'u64 shl (b mod 64))) != 0:
      graph[a * words + b div 64] = graph[a * words + b div 64] or
        (1'u64 shl (b mod 64))
      graph[b * words + a div 64] = graph[b * words + a div 64] or
        (1'u64 shl (a mod 64))
  var
    live = newSeq[uint64](words)
    active: seq[int]
    positions = newSeq[int](words)
  for owner, data in function.blocks:
    active.setLen(0)
    for word in 0 ..< words:
      live[word] = analysis.liveOut[owner * words + word] and allowed[word]
      if live[word] != 0:
        positions[word] = active.len
        active.add(word)
    template reads(span: Span) =
      ## Adds reads before the definition that supplies their current payload.
      for i in span.indices:
        let value = int(int32(function.operands[i]))
        let word = value div 64
        if (allowed[word] and (1'u64 shl (value mod 64))) == 0:
          continue
        if live[word] == 0:
          positions[word] = active.len
          active.add(word)
        live[word] = live[word] or (1'u64 shl (value mod 64))
    template defines(span: Span) =
      ## Conflicts definitions with live payloads, then kills their old ranges.
      for value in span.indices:
        let
          valueWord = value div 64
          valueBit = 1'u64 shl (value mod 64)
        if (allowed[valueWord] and valueBit) == 0:
          continue
        # Visit only nonempty words and accumulate the definition's row in
        # bulk. Reverse edges still name each live value to keep symmetry.
        for word in active:
          var bits = live[word]
          if word == valueWord:
            bits = bits and not valueBit
          graph[value * words + word] = graph[value * words + word] or bits
          while bits != 0:
            let other = word * 64 + countTrailingZeroBits(bits)
            graph[other * words + valueWord] =
              graph[other * words + valueWord] or valueBit
            bits = bits and (bits - 1)
        for other in span.indices:
          connect(value, other)
      for value in span.indices:
        let word = value div 64
        let previous = live[word]
        live[word] = previous and not (1'u64 shl (value mod 64))
        if previous != 0 and live[word] == 0:
          let position = positions[word]
          let last = active.pop()
          if position < active.len:
            active[position] = last
            positions[last] = position
    for i in data.terminator.edges.indices:
      reads(function.edges[i].arguments)
    defines(data.terminator.results)
    reads(data.terminator.arguments)
    for i in countdown(int(data.instructions.first + data.instructions.count) - 1,
        int(data.instructions.first)):
      defines(function.instructions[i].results)
      reads(function.instructions[i].arguments)
    defines(data.parameters)
  result = move(graph)

proc interference*(function: IrFunction): seq[uint64] =
  ## Computes liveness before building exact instruction-level conflicts.
  interference(function, analyzeLiveness(function))
