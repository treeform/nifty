## Fixed native storage layouts and runtime metadata.
import types, backend/irs

type
  NativeField* = object
    name*: string
    typ*, offset*: int
  NativeLayout* = object
    kind*: TypKind
    bytes*, align*, capacity*: int64
    dynamic*, owned*: bool
    typeId*: int64
    members*: seq[int]
    elem*, key*, val*: int
    lower*, upper*: int64
    dataOffset*, keyOffset*, valOffset*, okOffset*: int
    optional*: bool
    display*: string
    fields*: seq[NativeField]
  NativeHostKind* = enum
    ContainerHost, ReservedHost, ExternHost, LockHost, EmbeddedHost
  HostOperation* = enum
    ## Names a container service once, so dispatch does not compare strings.
    UnresolvedOperation, OtherOperation,
    AddOperation = "add", AddByteOperation = "addByte",
    AddNumOperation = "addNum", AddressOperation = "address",
    AtOperation = "at", ClearOperation = "clear",
    ContainsOperation = "contains", CopyFromOperation = "copyFrom",
    CopyRangeOperation = "copyRange", DeleteOperation = "delete",
    DiffOperation = "diff", DropOperation = "drop",
    EndsWithOperation = "endsWith", EqOperation = "eq", ExclOperation = "excl",
    FindOperation = "find", FindByteOperation = "findByte",
    GetOperation = "get", InclOperation = "incl",
    InitializeOperation = "initialize", InsertOperation = "insert",
    InterOperation = "inter", PeekOperation = "peek", PopOperation = "pop",
    PopByteOperation = "popByte", PushOperation = "push",
    PushMoveOperation = "pushMove", PutOperation = "put",
    RemoveOperation = "remove", ReserveOperation = "reserve",
    ResizeOperation = "resize", SetLenOperation = "setLen",
    StartsWithOperation = "startsWith", SubsetOperation = "subset",
    ToCStringOperation = "toCString", ToIntOperation = "toInt",
    UnionOperation = "union"
  NativeHost* = object
    kind*: NativeHostKind
    operation*, symbol*, library*: string
    receiverType*, resultType*: int
    paramTypes*, paramOffsets*: seq[int]
    paramVars*: seq[bool]
  ThreadPlan* = object
    name*: string
    count*, functionIndex*, arenaBytes*: int
  OwnedGlobal* = object
    offset*, layout*: int
  NativePlan* = object
    module*: IrModule
    globalBytes*: int
    initialData*: seq[byte]
    constantOffset*: int ## Read-only tables follow the variables from here.
    threads*: seq[ThreadPlan]
    hosts*: seq[NativeHost]
    layouts*: seq[NativeLayout]
    lockOffsets*, channelOffsets*: seq[int]
    ownedGlobals*: seq[OwnedGlobal]

proc hostOperation*(name: string): HostOperation =
  ## Resolves a container service name; unlisted names take the general path.
  for operation in AddOperation .. high(HostOperation):
    if $operation == name:
      return operation
  OtherOperation
