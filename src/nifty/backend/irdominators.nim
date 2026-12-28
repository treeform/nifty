import irs

type IrDominance* = object
  parents*, order*: seq[int]
  predecessors*, children*: seq[seq[int]]

proc dominance*(function: IrFunction): IrDominance =
  ## Builds reachable immediate dominators and preserves duplicate CFG edges.
  let count = function.blocks.len
  result.parents = newSeq[int](count)
  result.predecessors = newSeq[seq[int]](count)
  result.children = newSeq[seq[int]](count)
  for parent in result.parents.mitems:
    parent = -1
  if count == 0:
    return
  var
    visited = newSeq[bool](count)
    pending = @[(0, false)]
    order: seq[int]
  for owner, data in function.blocks:
    for i in data.terminator.edges.indices:
      result.predecessors[int32(function.edges[i].target)].add(owner)
  while pending.len > 0:
    let (owner, finished) = pending.pop()
    if finished:
      order.add(owner)
    elif not visited[owner]:
      visited[owner] = true
      pending.add((owner, true))
      for i in function.blocks[owner].terminator.edges.indices:
        pending.add((int(int32(function.edges[i].target)), false))
  var
    ranks = newSeq[int](count)
    parents = result.parents
  for i in 0 ..< order.len:
    ranks[order[order.high - i]] = i
  parents[0] = 0
  # Large joins can otherwise walk the same long ancestor chains repeatedly.
  # Build powers-of-two ancestors incrementally on the first pass, when every
  # known predecessor has already been processed. Later passes use a snapshot
  # only until the first parent change, then fall back to the current tree.
  var levels = 0
  if count >= 64:
    var remaining = count
    while remaining > 0:
      inc levels
      remaining = remaining shr 1
  var
    ancestors = newSeq[int](count * levels)
    depths = newSeq[int](if levels > 0: count else: 0)
    ancestorsValid = levels > 0
  proc remember(owner: int) =
    ## Records one node after its ancestors have been recorded.
    if levels == 0:
      return
    depths[owner] = depths[parents[owner]] + 1
    ancestors[owner * levels] = parents[owner]
    for level in 1 ..< levels:
      let previous = ancestors[owner * levels + level - 1]
      ancestors[owner * levels + level] =
        ancestors[previous * levels + level - 1]
  proc intersect(a, b: int): int =
    ## Finds a common ancestor in the current immediate dominator tree.
    var
      left = a
      right = b
    if ancestorsValid:
      if depths[left] < depths[right]:
        swap(left, right)
      var difference = depths[left] - depths[right]
      var level = 0
      while difference > 0:
        if (difference and 1) != 0:
          left = ancestors[left * levels + level]
        difference = difference shr 1
        inc level
      if left == right:
        return left
      for level in countdown(levels - 1, 0):
        let
          aboveLeft = ancestors[left * levels + level]
          aboveRight = ancestors[right * levels + level]
        if aboveLeft != aboveRight:
          left = aboveLeft
          right = aboveRight
      return parents[left]
    while left != right:
      if ranks[left] > ranks[right]:
        left = parents[left]
      else:
        right = parents[right]
    left
  var
    changed = true
    firstPass = true
  while changed:
    changed = false
    ancestorsValid = levels > 0
    if not firstPass:
      for i in countdown(order.len - 2, 0):
        remember(order[i])
    for i in countdown(order.len - 2, 0):
      let owner = order[i]
      var parent = -1
      for predecessor in result.predecessors[owner]:
        if parents[predecessor] >= 0:
          parent = if parent < 0: predecessor
            else: intersect(parent, predecessor)
      if parents[owner] != parent:
        parents[owner] = parent
        changed = true
        if not firstPass:
          ancestorsValid = false
      if firstPass:
        remember(owner)
    firstPass = false
  result.parents = move(parents)
  result.order = move(order)
  for owner in 1 ..< count:
    if result.parents[owner] >= 0:
      result.children[result.parents[owner]].add(owner)
