## Eligibility and static resource bounds for the scripting machine-code path.
import common, nativeplans
import backend/[engine, irinterpreters, irs]

type
  Visit = enum Unseen, Active, Done
  Cursor = tuple[routine, instruction: int]

proc callOrder(module: IrModule, entry: int): seq[int] =
  ## Lists only live call graph entries, callee first. Empty means invalid.
  if entry notin 0 ..< module.functions.len: return
  var visited = newSeq[Visit](module.functions.len)
  var stack: seq[Cursor] = @[(entry, 0)]
  visited[entry] = Active
  while stack.len > 0:
    let (routine, instruction) = stack[^1]
    let fn = addr module.functions[routine]
    if instruction == fn.instructions.len:
      result.add(routine)
      visited[routine] = Done
      stack.setLen(stack.len - 1)
      continue
    inc stack[^1].instruction
    let item = fn.instructions[instruction]
    if item.op != CallOp: continue
    let callee = int(item.target)
    if callee notin 0 ..< visited.len or visited[callee] == Active: return @[]
    if visited[callee] == Unseen:
      visited[callee] = Active
      stack.add((callee, 0))

proc located(module: IrModule, location: LocationId, reason: string): string =
  ## Names the script line that needs an unsupported facility.
  let index = int(location)
  if index notin 0 ..< module.locations.len: return reason
  let source = module.locations[index]
  locOf(int(source.file) * fileLineBase + int(source.line)) & ": " & reason

proc scriptNativeLimits*(plan: NativePlan, interpreted: IrInterpreterPlan,
    maxCallDepth: int, memoryAvailable: int64):
    tuple[reason: string, frameBytes: int64, guarded: bool] =
  ## Supports checked routines, containers and callbacks on the calling thread.
  ## Uses the interpreter's frame costs. A program whose deepest calls could
  ## exceed a limit is guarded: it checks limits as it enters each routine.
  if plan.module.pointerBytes != 8 or plan.threads.len != 1 or plan.threads[0].count != 1:
    return ("native scripts require one 64-bit entry point", 0'i64, false)
  if plan.lockOffsets.len != 0 or plan.channelOffsets.len != 0:
    return ("native scripts cannot create locks or channels", 0'i64, false)
  let order = plan.module.callOrder(plan.threads[0].functionIndex)
  if order.len == 0: return ("native scripts require an acyclic call graph", 0'i64, false)
  var depths = newSeq[int](plan.module.functions.len)
  var frames = newSeq[int64](plan.module.functions.len)
  for routine in order:
    let fn = addr plan.module.functions[routine]
    if fn.failureMode != NoFailCall:
      return ("native scripts require direct calls without IR failure continuations", 0'i64, false)
    for v in fn.values:
      if v.valueType == Float32x2Type:
        return ("native scripts require scalar floating-point operations", 0'i64, false)
    for basicBlock in fn.blocks:
      if basicBlock.terminator.kind notin {JumpTerminator, BranchTerminator, ReturnTerminator}:
        return ("native scripts require ordinary control flow", 0'i64, false)
    var depth = 0
    var frame: int64
    for item in fn.instructions:
      case item.op
      of CallOp:
        depth = max(depth, depths[item.target])
        frame = max(frame, frames[item.target])
      of HostCallOp:
        let host = addr plan.hosts[plan.module.hosts[item.target].binding]
        if host.kind in {ReservedHost, LockHost}:
          return (plan.module.located(item.location,
            "scripts cannot use the '" & host.operation & "' service"), 0'i64, false)
      of IndirectCallOp:
        return (plan.module.located(item.location,
          "native scripts require a static call graph"), 0'i64, false)
      else: discard
    depth += 1
    frame += interpreted.frameCharge(routine)
    if depth > maxCallDepth or frame > memoryAvailable: result.guarded = true
    depths[routine] = depth
    frames[routine] = frame
  result.frameBytes = frames[order[^1]]

proc scriptNativeStack*(plan: NativePlan, image: NativeImage): int64 =
  ## Bounds the actual emitted call stack, or returns -1 for an invalid image.
  ## The runtime invokes the script routine directly, without a wrapper frame.
  if plan.threads.len != 1 or image.frameBytes.len != plan.module.functions.len:
    return -1
  let order = plan.module.callOrder(plan.threads[0].functionIndex)
  if order.len == 0: return -1
  var totals = newSeq[int64](image.frameBytes.len)
  for routine in order:
    var child = 0'i64
    for item in plan.module.functions[routine].instructions:
      if item.op == CallOp: child = max(child, totals[item.target])
    if image.frameBytes[routine] < 0: return -1
    totals[routine] = image.frameBytes[routine] + child
  totals[order[^1]]
