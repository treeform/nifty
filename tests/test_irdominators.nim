## Checks immediate dominators against an independent set-intersection solver.
import nifty/backend/[irs, irdominators]

proc graph(edges: seq[seq[int]]): IrFunction =
  for targets in edges:
    result.blocks.add(IrBlock(terminator: IrTerminator(
      kind: if targets.len == 0: ReturnTerminator else: BranchTerminator,
      edges: Span(first: int32(result.edges.len), count: int32(targets.len)))))
    for target in targets:
      result.edges.add(IrEdge(target: BlockId(target)))

proc check(edges: seq[seq[int]]) =
  let count = edges.len
  let actual = graph(edges).dominance()
  var reachable = newSeq[bool](count)
  var pending: seq[int]
  if count > 0:
    pending.add(0)
  while pending.len > 0:
    let owner = pending.pop()
    if not reachable[owner]:
      reachable[owner] = true
      pending.add(edges[owner])
  var predecessors = newSeq[seq[int]](count)
  for owner, targets in edges:
    for target in targets:
      predecessors[target].add(owner)
  doAssert actual.predecessors == predecessors
  var sets = newSeq[seq[bool]](count)
  for owner in 0 ..< count:
    sets[owner] = newSeq[bool](count)
    for value in 0 ..< count:
      sets[owner][value] = reachable[owner] and reachable[value] and
        (owner != 0 or value == 0)
  var changed = true
  while changed:
    changed = false
    for owner in 1 ..< count:
      if not reachable[owner]:
        continue
      var common = newSeq[bool](count)
      for value in 0 ..< count:
        common[value] = reachable[value]
        for predecessor in predecessors[owner]:
          if reachable[predecessor]:
            common[value] = common[value] and sets[predecessor][value]
      common[owner] = true
      if sets[owner] != common:
        sets[owner] = move(common)
        changed = true
  var children = newSeq[seq[int]](count)
  for owner in 0 ..< count:
    var expected = if owner == 0: 0 else: -1
    var deepest = 0
    if owner != 0 and reachable[owner]:
      for candidate in 0 ..< count:
        if candidate != owner and sets[owner][candidate]:
          var depth = 0
          for dominates in sets[candidate]:
            if dominates:
              inc depth
          if depth > deepest:
            deepest = depth
            expected = candidate
    doAssert actual.parents[owner] == expected,
      "wrong dominator for block " & $owner
    if owner != 0 and expected >= 0:
      children[expected].add(owner)
  doAssert actual.children == children

check(@[])
check(@[@[0]])
check(@[@[1], @[2], @[], @[3]])
block:
  var edges = newSeq[seq[int]](80)
  edges[0] = @[1, 2]
  edges[1] = @[3]
  edges[2] = @[3]
  edges[3] = @[1, 2]
  edges[79] = @[79]
  check(edges) # Irreducible reachable cycle and an unreachable self-loop.
for count in [63, 64, 65, 160]:
  var edges = newSeq[seq[int]](count)
  for owner in 0 ..< count - 1:
    edges[owner] = @[owner + 1, count - 1]
  check(edges) # Many exits from a deep chain, including duplicate edges.
  edges[^1] = @[1, count div 2]
  check(edges) # Multiple overlapping cycles force parent refinement.

var random = 0x91e10da5'u32
proc next(bound: int): int =
  random = random * 1664525'u32 + 1013904223'u32
  int(random mod uint32(bound))

for trial in 0 ..< 48:
  let count = [2, 17, 63, 64, 65, 96, 160, 193][trial mod 8]
  var edges = newSeq[seq[int]](count)
  for owner in 0 ..< count:
    if owner < count * 3 div 4:
      edges[owner].add(owner + 1)
    if next(4) != 0:
      edges[owner].add(next(count))
  check(edges)

echo "IR dominator tests passed"
