## Precompiled memory64 startup and shared container ownership services.
import nifty/[common, types, nativeplans, nativecontainers, wasmmetadata]

var metadata {.importc: "nifty_metadata".}: byte

when defined(niftyWasmMt):
  type
    WasmChannel = object
      address: pointer
      mutex: int32
      vacantSeq: int32
      availSeq: int32
    WasmContext = object
      globals, hosts: pointer
      plan: ptr NativePlan
      memory: NativeMemory
      operations: seq[HostOperation]
      channels: ptr UncheckedArray[WasmChannel]
      channelCount: int
    WasmEntry = proc(context, arena: pointer, entryIndex: int64,
      stackTop, stackBase: uint64) {.cdecl.}

  proc futexLock(m: ptr int32) {.importc: "nf_futex_lock", cdecl, raises: [].}
  proc futexUnlock(m: ptr int32) {.importc: "nf_futex_unlock", cdecl, raises: [].}
  proc futexLoad(p: ptr int32): int32 {.importc: "nf_futex_load", cdecl, raises: [].}
  proc futexWait(seqp: ptr int32, expected: int32)
      {.importc: "nf_futex_wait", cdecl, raises: [].}
  proc futexWakeOne(seqp: ptr int32)
      {.importc: "nf_futex_wake_one", cdecl, raises: [].}
  proc heapLock() {.importc: "nf_heap_lock", cdecl, raises: [].}
  proc heapUnlock() {.importc: "nf_heap_unlock", cdecl, raises: [].}
  proc prepareThreads(workerCount: int32)
      {.importc: "nf_prepare_threads", cdecl, raises: [].}
  proc spawnThread(slot: int32, cStackTop, niftyStackTop, niftyStackBase: uint64,
      entryIndex: int64, context, arena: pointer): int32
      {.importc: "nf_spawn_thread", cdecl, raises: [].}
  proc waitThreads() {.importc: "nf_wait_threads", cdecl, raises: [].}
  proc stackRegionBase(): uint64
      {.importc: "nf_stack_region_base", cdecl, raises: [].}
else:
  type
    WasmContext = object
      globals, hosts: pointer
      plan: ptr NativePlan
      memory: NativeMemory
      operations: seq[HostOperation]
    WasmEntry = proc(context, arena: pointer) {.cdecl.}

proc getEntry(): pointer {.importc: "nf_get_entry", cdecl, raises: [].}
  ## Loads the entry through a retained pointer after module rewriting.
proc emit(fd: uint32, data: pointer, size: int)
    {.importc: "nf_emit", cdecl, raises: [].}
  ## Emits a full-width memory span through staged WASI output.
proc exit(status: uint32)
    {.importc: "nf_exit", cdecl, noreturn, raises: [].}
  ## Terminates a standalone WASM invocation with its failure status.

when defined(niftyWasmMt):
  proc ptrOffset(p: pointer, delta: int): pointer {.inline.} =
    cast[pointer](cast[uint](p) + uint(delta))

  proc executeChannel(runtime: ptr WasmContext, host: NativeHost,
      receiver, args, output: pointer) =
    var ch: ptr WasmChannel = nil
    for i in 0 ..< runtime.channelCount:
      if runtime.channels[i].address == receiver:
        ch = addr runtime.channels[i]
        break
    if ch == nil:
      const Msg = "nifty: channel has no startup synchronization\n"
      emit(2, cast[pointer](Msg.cstring), Msg.len)
      exit(1)
    template layout: untyped = runtime.plan.layouts[host.receiverType]
    template element: untyped = runtime.plan.layouts[layout.elem]
    let
      length = cast[ptr int64](receiver)
      head = cast[ptr int64](ptrOffset(receiver, 8))
    futexLock(addr ch.mutex)
    if host.operation == "send":
      while length[] >= layout.capacity:
        let seqVal = futexLoad(addr ch.vacantSeq)
        futexUnlock(addr ch.mutex)
        futexWait(addr ch.vacantSeq, seqVal)
        futexLock(addr ch.mutex)
      let index = (head[] + length[]) mod layout.capacity
      copyValue(ptrOffset(receiver, layout.dataOffset + int(index * element.bytes)),
        ptrOffset(args, host.paramOffsets[0]), element,
        runtime.plan.layouts[host.paramTypes[0]])
      inc length[]
      futexWakeOne(addr ch.availSeq)
    else:
      while length[] == 0:
        let seqVal = futexLoad(addr ch.availSeq)
        futexUnlock(addr ch.mutex)
        futexWait(addr ch.availSeq, seqVal)
        futexLock(addr ch.mutex)
      copyMem(output,
        ptrOffset(receiver, layout.dataOffset + int(head[] * element.bytes)),
        int(element.bytes))
      head[] = (head[] + 1) mod layout.capacity
      dec length[]
      futexWakeOne(addr ch.vacantSeq)
    futexUnlock(addr ch.mutex)

proc dispatch(context: pointer, hostId: int64,
    receiver, args, output: pointer)
    {.cdecl, exportc: "nifty_dispatch".} =
  ## Dispatches shared container helpers, channels, and lock operations.
  let runtime = cast[ptr WasmContext](context)
  if hostId < 0 or hostId >= runtime.plan.hosts.len:
    const Msg = "nifty: invalid WASM host index\n"
    emit(2, cast[pointer](Msg.cstring), Msg.len)
    exit(1)
  template host: untyped = runtime.plan.hosts[int(hostId)]
  case host.kind
  of ContainerHost:
    when defined(niftyWasmMt):
      if runtime.plan.layouts[host.receiverType].kind == ChannelType:
        executeChannel(runtime, host, receiver, args, output)
      else:
        heapLock()
        try:
          executeContainer(host, runtime.plan.layouts, receiver, args, output,
            runtime.memory, runtime.operations[int(hostId)])
        finally:
          heapUnlock()
    else:
      executeContainer(host, runtime.plan.layouts, receiver, args, output,
        runtime.memory, runtime.operations[int(hostId)])
  of LockHost:
    when defined(niftyWasmMt):
      let lockWord = cast[ptr int32](receiver)
      if host.operation == "lock":
        futexLock(lockWord)
      else:
        futexUnlock(lockWord)
    else:
      discard
  of ReservedHost, ExternHost, EmbeddedHost:
    const Msg = "nifty: invalid WASM dispatched host\n"
    emit(2, cast[pointer](Msg.cstring), Msg.len)
    exit(1)

proc stackFailure() {.cdecl, exportc: "nifty_stack_failure", noreturn.} =
  ## Reports a generated program's checked stack exhaustion.
  const Message = "nifty: WASM stack exhausted\n"
  emit(2, cast[pointer](Message.cstring), Message.len)
  exit(1)

proc execute(plan: var NativePlan) =
  ## Initializes globals, channels, and per-thread stacks/arenas, then runs all threads.
  var globals = newSeq[byte](max(16, plan.globalBytes))
  if plan.initialData.len > 0:
    copyMem(addr globals[0], addr plan.initialData[0], plan.initialData.len)
  # Resolve operation names once before starting any worker. The table
  # stays read-only and the context outlives all calls to nifty_dispatch.
  var runtime = WasmContext(globals: addr globals[0], plan: addr plan,
    operations: newSeq[HostOperation](plan.hosts.len))
  for i, host in plan.hosts:
    if host.kind == ContainerHost:
      runtime.operations[i] = hostOperation(host.operation)
  when defined(niftyWasmMt):
    var channels: seq[WasmChannel]
    for offset in plan.channelOffsets:
      channels.add(WasmChannel(address: ptrOffset(addr globals[0], offset)))
    if channels.len > 0:
      runtime.channels = cast[ptr UncheckedArray[WasmChannel]](addr channels[0])
      runtime.channelCount = channels.len
    defer:
      for i in countdown(plan.ownedGlobals.high, 0):
        let owned = plan.ownedGlobals[i]
        dropOwned(plan.layouts, owned.layout, addr globals[owned.offset],
          runtime.memory)
    var
      entries: seq[int64]
      arenaSizes: seq[int]
    for t in plan.threads:
      for _ in 0 ..< t.count:
        entries.add(int64(t.functionIndex))
        arenaSizes.add(max(16, t.arenaBytes))
    let total = entries.len
    if total == 0:
      return
    var arenas = newSeq[seq[byte]](total)
    for i in 0 ..< total:
      arenas[i] = newSeq[byte](arenaSizes[i])
    let
      niftyStackSize = 262144'u64 # 256 KiB per worker thread
      cStackSize = 131072         # 128 KiB C stack per worker thread
    var
      workerNiftyStacks = newSeq[seq[byte]](max(0, total - 1))
      workerCStacks = newSeq[seq[byte]](max(0, total - 1))
    if total > 1:
      prepareThreads(int32(total - 1))
      for i in 1 ..< total:
        workerNiftyStacks[i - 1] = newSeq[byte](int(niftyStackSize) + 64)
        workerCStacks[i - 1] = newSeq[byte](cStackSize)
        let
          nBase = cast[uint64](addr workerNiftyStacks[i - 1][0])
          nTop = (nBase + niftyStackSize + 64) and (not 15'u64)
          cBase = cast[uint64](addr workerCStacks[i - 1][0])
          cTop = (cBase + uint64(cStackSize)) and (not 15'u64)
        if spawnThread(int32(i - 1), cTop, nTop, nBase, entries[i],
            addr runtime, addr arenas[i][0]) < 0:
          const Msg = "nifty: failed to spawn WASM worker thread\n"
          emit(2, cast[pointer](Msg.cstring), Msg.len)
          exit(1)
    let
      mainBase = stackRegionBase()
      mainTop = (mainBase + 4194304'u64 + 64'u64) and (not 15'u64)
    cast[WasmEntry](getEntry())(addr runtime, addr arenas[0][0],
      entries[0], mainTop, mainBase)
    if total > 1:
      waitThreads()
  else:
    var arena = newSeq[byte](max(16, plan.threads[0].arenaBytes))
    defer:
      for i in countdown(plan.ownedGlobals.high, 0):
        let owned = plan.ownedGlobals[i]
        dropOwned(plan.layouts, owned.layout, addr globals[owned.offset],
          runtime.memory)
    cast[WasmEntry](getEntry())(addr runtime, addr arena[0])

try:
  let
    data = cast[ptr UncheckedArray[byte]](addr metadata)
    size = wasmMetadataSize(data.toOpenArray(0, WasmMetadataHeader - 1))
  var bytes = newString(size)
  copyMem(addr bytes[0], addr metadata, size)
  var plan = deserializeWasmMetadata(bytes)
  execute(plan)
except CatchableError as failure:
  let message = "nifty: " & failure.msg & "\n"
  emit(2, cast[pointer](message.cstring), message.len)
  exit(1)
