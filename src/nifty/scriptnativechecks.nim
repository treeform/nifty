## Eligibility and static resource bounds for the scripting machine-code path.
import types, nativeplans
import backend/[engine, irinterpreters, irs]

const MaxScriptMachineStack = 64 * 1024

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

proc nativeHostSupported(plan: NativePlan, target: int): bool =
  let host = addr plan.hosts[plan.module.hosts[target].binding]
  if host.kind != EmbeddedHost or host.operation.len == 0 or host.operation[0] == '$':
    return false
  template scalar(layout: int): bool =
    plan.layouts[layout].kind in {IntType, types.BoolType} and
      not plan.layouts[layout].optional
  if host.resultType >= 0 and not scalar(host.resultType): return false
  for i, layout in host.paramTypes:
    if host.paramVars[i] or not scalar(layout): return false
  true

proc scriptNativeLimits*(plan: NativePlan, interpreted: IrInterpreterPlan,
    maxCallDepth: int, memoryAvailable: int64): tuple[reason: string, frameBytes: int64] =
  ## Supports checked integer routines and static storage with scalar callbacks.
  ## Uses the interpreter's frame costs, preserving behavior at tight limits.
  if plan.module.pointerBytes != 8 or plan.threads.len != 1 or plan.threads[0].count != 1:
    return ("native scripts require one 64-bit entry point", 0'i64)
  if plan.ownedGlobals.len != 0 or plan.lockOffsets.len != 0 or plan.channelOffsets.len != 0:
    return ("native scripts require static global storage", 0'i64)
  let order = plan.module.callOrder(plan.threads[0].functionIndex)
  if order.len == 0: return ("native scripts require an acyclic call graph", 0'i64)
  var depths = newSeq[int](plan.module.functions.len)
  var frames = newSeq[int64](plan.module.functions.len)
  for routine in order:
    let fn = addr plan.module.functions[routine]
    if fn.failureMode != NoFailCall:
      return ("native scripts require direct calls without IR failure continuations", 0'i64)
    for v in fn.values:
      if v.valueType in {Float32Type, Float64Type, Float32x2Type}:
        return ("native scripts require integer or Boolean operations", 0'i64)
    for basicBlock in fn.blocks:
      if basicBlock.terminator.kind notin {JumpTerminator, BranchTerminator, ReturnTerminator}:
        return ("native scripts require ordinary control flow", 0'i64)
    var depth = 0
    var frame: int64
    for item in fn.instructions:
      case item.op
      of CallOp:
        depth = max(depth, depths[item.target])
        frame = max(frame, frames[item.target])
      of HostCallOp:
        if not plan.nativeHostSupported(int(item.target)):
          return ("native scripts require scalar embedded callbacks", 0'i64)
      of IndirectCallOp:
        return ("native scripts require a static call graph", 0'i64)
      else: discard
    depth += 1
    frame += interpreted.frameCharge(routine)
    if depth > maxCallDepth: return ("native script may exceed the call-depth limit", 0'i64)
    if frame > memoryAvailable: return ("native script may exceed the memory limit", 0'i64)
    depths[routine] = depth
    frames[routine] = frame
  ("", frames[order[^1]])

proc scriptNativeStackFits*(plan: NativePlan, image: NativeImage): bool =
  ## Bounds the actual emitted call stack. The guarded entry invokes the
  ## script routine directly, so there is no executable wrapper frame.
  if plan.threads.len != 1 or image.frameBytes.len != plan.module.functions.len:
    return false
  let order = plan.module.callOrder(plan.threads[0].functionIndex)
  if order.len == 0: return false
  var totals = newSeq[int](image.frameBytes.len)
  for routine in order:
    var child = 0
    for item in plan.module.functions[routine].instructions:
      if item.op == CallOp: child = max(child, totals[item.target])
    let own = image.frameBytes[routine]
    if own < 0 or own > MaxScriptMachineStack - child: return false
    totals[routine] = own + child
  true
