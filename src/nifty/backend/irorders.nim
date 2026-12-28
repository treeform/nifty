import irs, irdominators

type LoopNest = object
  depths: seq[int32]
  ## Counts the natural loops containing each block.
  outer: seq[int]
  ## Names the header of the innermost other loop around each block, or -1.
  headers: seq[bool]

proc loopNest(function: IrFunction): LoopNest =
  ## Finds natural loops and their nesting from dominating back edges.
  let
    count = function.blocks.len
    tree = function.dominance()
  result.depths = newSeq[int32](count)
  result.outer = newSeq[int](count)
  result.headers = newSeq[bool](count)
  var
    latches = newSeq[seq[int]](count)
    bodies = newSeq[seq[int]](count)
    marks = newSeq[int32](count)
    pending: seq[int]
    starts = newSeq[int](count)
    finishes = newSeq[int](count)
  # A dominator's descendants occupy one interval in a tree traversal.
  # Classify every CFG edge without walking a long ancestor chain again.
  if count > 0:
    var
      stack = @[(0, false)]
      position = 0
    while stack.len > 0:
      let (owner, finished) = stack.pop()
      if finished:
        finishes[owner] = position
      else:
        starts[owner] = position
        inc position
        stack.add((owner, true))
        for child in tree.children[owner]:
          stack.add((child, false))
  for owner, data in function.blocks:
    result.outer[owner] = -1
    if tree.parents[owner] < 0:
      continue
    for i in data.terminator.edges.indices:
      let header = int(int32(function.edges[i].target))
      # A back edge targets a block dominating its source.
      if starts[header] <= starts[owner] and starts[owner] < finishes[header]:
        latches[header].add(owner)
  for header in 0 ..< count:
    if latches[header].len == 0:
      continue
    let stamp = int32(header + 1)
    result.headers[header] = true
    marks[header] = stamp
    inc result.depths[header]
    pending.setLen(0)
    for latch in latches[header]:
      if marks[latch] != stamp:
        marks[latch] = stamp
        pending.add(latch)
    while pending.len > 0:
      let owner = pending.pop()
      inc result.depths[owner]
      bodies[header].add(owner)
      for predecessor in tree.predecessors[owner]:
        if marks[predecessor] != stamp and tree.parents[predecessor] >= 0:
          marks[predecessor] = stamp
          pending.add(predecessor)
  # Nested headers are strictly deeper, so the deepest container is innermost.
  for header in 0 ..< count:
    for owner in bodies[header]:
      let current = result.outer[owner]
      if current < 0 or result.depths[header] > result.depths[current]:
        result.outer[owner] = header

proc loopDepths*(function: IrFunction): seq[int32] =
  ## Counts the natural loops containing each block.
  function.loopNest().depths

proc exitDistance(function: IrFunction, start: int): int =
  ## Counts the jumps before a straight path ends the procedure. Paths that
  ## reach another decision first report a distance beyond every exit.
  var owner = start
  for step in 0 ..< 8:
    let terminator = function.blocks[owner].terminator
    case terminator.kind
    of ReturnTerminator, UnreachableTerminator, FailTerminator,
        PropagateTerminator:
      return step
    of JumpTerminator:
      owner = int(int32(function.edges[terminator.edges.first].target))
    else:
      break
  int.high

proc orderBlocks*(function: var IrFunction): bool =
  ## Places reachable blocks in reverse postorder without changing their work.
  ## Loop exits and procedure exits follow the paths that continue working, so
  ## loop bodies stay contiguous and their checks fall through when they pass.
  if function.blocks.len < 2:
    return
  when defined(nimkeyNoIrExitOrder):
    let depths = newSeq[int32](function.blocks.len)
  else:
    let
      nest = function.loopNest()
      depths = nest.depths
  var
    visited = newSeq[bool](function.blocks.len)
    pending = @[(0, false)]
    postorder: seq[int]
    order: seq[int]
  while pending.len > 0:
    let (owner, finished) = pending.pop()
    if finished:
      postorder.add(owner)
    elif not visited[owner]:
      visited[owner] = true
      pending.add((owner, true))
      # Visiting later edges first places true successors earlier on reversal.
      let terminator = function.blocks[owner].terminator
      var exitFirst = false
      when not defined(nimkeyNoIrExitOrder):
        if terminator.kind == BranchTerminator and terminator.edges.count == 2:
          let
            yes = int(int32(function.edges[terminator.edges.first].target))
            no = int(int32(function.edges[terminator.edges.first + 1].target))
          exitFirst = depths[yes] < depths[no] or
            (depths[yes] == depths[no] and
              function.exitDistance(yes) < function.exitDistance(no))
      if exitFirst:
        pending.add((int(function.edges[terminator.edges.first + 1].target),
          false))
        pending.add((int(function.edges[terminator.edges.first].target), false))
      else:
        for i in terminator.edges.indices:
          pending.add((int(function.edges[i].target), false))
  when defined(nimkeyNoIrExitOrder):
    for i in countdown(postorder.high, 0):
      order.add(postorder[i])
  else:
    # Keep each loop contiguous: blocks that left a loop follow its last block.
    # A header precedes its body in reverse postorder, and forward edges only
    # enter a loop at its header, so the result still orders forward edges.
    var
      members = newSeq[seq[int]](function.blocks.len)
      roots: seq[int]
      work: seq[int]
    for i in countdown(postorder.high, 0):
      let owner = postorder[i]
      if nest.outer[owner] < 0:
        roots.add(owner)
      else:
        members[nest.outer[owner]].add(owner)
    for i in countdown(roots.high, 0):
      work.add(roots[i])
    while work.len > 0:
      let owner = work.pop()
      order.add(owner)
      if nest.headers[owner]:
        for i in countdown(members[owner].high, 0):
          work.add(members[owner][i])
  for owner in 0 ..< function.blocks.len:
    if not visited[owner]:
      order.add(owner)
  for index, owner in order:
    result = result or index != owner
  if not result:
    return
  var
    mapping = newSeq[BlockId](order.len)
    blocks: seq[IrBlock]
    remapped = newSeq[bool](function.edges.len)
  for index, owner in order:
    mapping[owner] = BlockId(index)
    blocks.add(function.blocks[owner])
  # Shared edges are remapped once; unused pool records stay untouched.
  for data in blocks:
    for i in data.terminator.edges.indices:
      if not remapped[i]:
        remapped[i] = true
        function.edges[i].target = mapping[int(function.edges[i].target)]
  function.blocks = move(blocks)
