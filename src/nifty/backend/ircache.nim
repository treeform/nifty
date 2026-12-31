## Per-function IR content hashing and native code cache types for incremental builds.
import std/tables
import irs as ir

type
  NativeCallSite* = object
    offset*: int  ## Word index (ARM64) or rel32 byte offset (AMD64) within function code.
    target*: int  ## Callee function index in module.functions.

  CachedArm64Function* = object
    words*: seq[uint32]
    frameBytes*: int
    callSites*: seq[NativeCallSite]

  CachedAmd64Function* = object
    bytes*: seq[byte]
    frameBytes*: int
    callSites*: seq[NativeCallSite]

  NativeCodeCache* = object
    arm64*: Table[uint64, CachedArm64Function]
    amd64*: Table[uint64, CachedAmd64Function]
    hits*, misses*: int

template mix(h: var uint64, v: uint64) =
  h = (h xor v) * 0x100000001b3'u64

proc mixSig(h: var uint64, sig: ir.IrSignature) =
  h.mix(uint64(sig.parameters.len))
  for p in sig.parameters: h.mix(uint64(ord(p)))
  h.mix(uint64(sig.returns.len))
  for r in sig.returns: h.mix(uint64(ord(r)))
  h.mix(uint64(sig.parameterStorage.len))
  for s in sig.parameterStorage: h.mix(cast[uint64](int64(s)))
  h.mix(uint64(sig.returnStorage.len))
  for s in sig.returnStorage: h.mix(cast[uint64](int64(s)))

proc hashIrFunction*(module: ir.IrModule, index: int): uint64 =
  ## Exact content hash of all inputs that affect native codegen for function `index`.
  result = 0xcbf29ce484222325'u64
  let fn = module.functions[index]
  result.mix(uint64(module.pointerBytes))
  result.mix(if index == 0: 1'u64 else: 0'u64)
  result.mix(if fn.directOnly: 1'u64 else: 0'u64)
  result.mix(if fn.exclusiveReferences: 1'u64 else: 0'u64)
  result.mixSig(fn.signature)
  result.mix(uint64(fn.values.len))
  for v in fn.values:
    result.mix(uint64(ord(v.valueType)))
    result.mix(cast[uint64](int64(v.storage)))
  result.mix(uint64(fn.blocks.len))
  for b in fn.blocks:
    result.mix(cast[uint64](int64(b.parameters.first)))
    result.mix(cast[uint64](int64(b.parameters.count)))
    result.mix(cast[uint64](int64(b.instructions.first)))
    result.mix(cast[uint64](int64(b.instructions.count)))
    result.mix(uint64(ord(b.terminator.kind)))
    result.mix(cast[uint64](int64(b.terminator.arguments.first)))
    result.mix(cast[uint64](int64(b.terminator.arguments.count)))
    result.mix(cast[uint64](int64(b.terminator.edges.first)))
    result.mix(cast[uint64](int64(b.terminator.edges.count)))
  result.mix(uint64(fn.operands.len))
  for op in fn.operands:
    result.mix(cast[uint64](int64(op)))
  result.mix(uint64(fn.edges.len))
  for e in fn.edges:
    result.mix(cast[uint64](int64(e.target)))
    result.mix(cast[uint64](int64(e.arguments.first)))
    result.mix(cast[uint64](int64(e.arguments.count)))
  result.mix(uint64(fn.instructions.len))
  for item in fn.instructions:
    result.mix(uint64(ord(item.op)))
    result.mix(cast[uint64](int64(item.arguments.first)))
    result.mix(cast[uint64](int64(item.arguments.count)))
    result.mix(cast[uint64](int64(item.results.first)))
    result.mix(cast[uint64](int64(item.results.count)))
    result.mix(item.bits)
    result.mix(cast[uint64](item.offset))
    result.mix(cast[uint64](int64(item.alignment)))
    result.mix(cast[uint64](int64(item.byteCount)))
    result.mix(uint64(ord(item.comparison)))
    result.mix(if item.volatile: 1'u64 else: 0'u64)
    result.mix(cast[uint64](int64(item.target)))
    case item.op
    of ir.GlobalAddressOp:
      if item.target >= 0 and item.target < module.globals.len:
        result.mix(cast[uint64](module.globals[item.target].offset))
    of ir.FieldAddressOp:
      if item.target >= 0 and item.target < module.fields.len:
        result.mix(cast[uint64](module.fields[item.target].offset))
    of ir.HostCallOp:
      if item.target >= 0 and item.target < module.hosts.len:
        result.mix(cast[uint64](int64(module.hosts[item.target].binding)))
        result.mix(uint64(module.hosts[item.target].resetFloatMode))
        result.mixSig(module.hosts[item.target].signature)
    of ir.CallOp:
      if item.target >= 0 and item.target < module.functions.len:
        result.mix(if module.functions[item.target].directOnly: 1'u64 else: 0'u64)
        result.mixSig(module.functions[item.target].signature)
    else:
      discard
