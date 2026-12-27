## Prices container services by the storage that each operation touches.
## Every scripting backend charges these costs, so work limits agree.
import nativecontainers, nativeplans, types

const ServiceCost = 16'i64 ## Descriptor reads and dispatch of any operation.

proc contentBytes(layouts: seq[NativeLayout], id: int, address: pointer,
    liveBytes: int64): int64 =
  ## Bounds a traversal of one value. Nested owners can reach any allocation.
  template layout: untyped = layouts[id]
  if address == nil or layout.optional:
    return layout.bytes + (if layout.owned: liveBytes else: 0)
  case layout.kind
  of StringType:
    ServiceCost + cast[ptr int64](address)[]
  of SeqType:
    if layouts[layout.elem].owned: layout.bytes + liveBytes
    else: ServiceCost + cast[ptr int64](address)[] * layouts[layout.elem].bytes
  else:
    layout.bytes + (if layout.owned: liveBytes else: 0)

proc inputBytes(host: NativeHost, layouts: seq[NativeLayout], args: pointer,
    liveBytes: int64): int64 =
  ## Not nested in containerCost: a closure would copy every layout per call.
  result = ServiceCost
  for i, id in host.paramTypes:
    let argument = at(args, host.paramOffsets[i])
    let address = if i < host.paramVars.len and host.paramVars[i]:
        cast[ptr pointer](argument)[]
      else: argument
    result += layouts.contentBytes(id, address, liveBytes)
  if host.resultType >= 0: result += layouts[host.resultType].bytes

proc containerCost*(host: NativeHost, operation: HostOperation,
    layouts: seq[NativeLayout], receiver, args: pointer,
    liveBytes: int64): int64 =
  ## Bounds the bytes that one container operation reads or writes.
  ## Allocation requests are charged separately by the script memory pool.
  template layout: untyped = layouts[host.receiverType]
  template argument(index: int): pointer = at(args, host.paramOffsets[index])
  template inputs(): int64 = inputBytes(host, layouts, args, liveBytes)
  template whole(): int64 =
    inputs() + layouts.contentBytes(host.receiverType, receiver, liveBytes)
  if layout.optional: return whole()
  case layout.kind
  of SeqType, StringType, QueueType:
    let owners = layout.kind != StringType and layouts[layout.elem].owned
    let element = if layout.kind == StringType: 1'i64
      else: layouts[layout.elem].bytes
    case operation
    of AddOperation, PushOperation, PushMoveOperation, AddByteOperation,
        AddNumOperation, PopOperation, PopByteOperation, PeekOperation,
        GetOperation, ReserveOperation:
      inputs()
    of ClearOperation, DropOperation:
      if owners: whole() else: ServiceCost
    of ResizeOperation, SetLenOperation:
      if owners: return whole()
      let wanted = integer(argument(0), layouts[host.paramTypes[0]])
      let changed = max(0'i64, wanted - cast[ptr int64](receiver)[])
      # An impossible request fails before it touches any element.
      if changed > high(int64) div 4 div element: ServiceCost
      else: ServiceCost + changed * element
    else: whole()
  of SetType, DenseMapType:
    case operation
    of ContainsOperation, InclOperation, ExclOperation, PutOperation,
        RemoveOperation, GetOperation, AtOperation, AddressOperation:
      inputs() + (if layout.kind == DenseMapType: layouts[layout.val].bytes else: 0)
    else: whole()
  of SparseMapType:
    let entry = layouts[layout.key].bytes + layouts[layout.val].bytes
    case operation
    of ContainsOperation, GetOperation, AtOperation, AddressOperation:
      # A search compares one key for each halving of the live entries.
      var steps = 1'i64
      var count = cast[ptr int64](receiver)[]
      while count > 0:
        inc steps
        count = count shr 1
      inputs() + steps * layouts[layout.key].bytes
    of PutOperation, RemoveOperation:
      inputs() + (cast[ptr int64](receiver)[] + 1) * entry
    else: whole()
  else: whole()
