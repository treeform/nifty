## Emits verified Nifty IR to relocatable native machine code.
## Public entries accept (context, arguments, returned, reserved) pointers.
## Hosts use scalar C signatures, including native stack arguments.
## Aggregate and variadic C signatures are outside this backend contract.
import common, irs, irmachines, iramds, memories, ircache
export irs, ircache

type
  NativeTarget* = enum
    Arm64Target, Amd64Target

  NativeImage* = object
    bytes*: seq[byte]
    offsets*: seq[int]
    frameBytes*: seq[int]
    ## Includes locals, outgoing arguments, saved registers, and AMD64 return IP.
    wrapperFrameBytes*: int
    target*: NativeTarget

proc emitNative*(module: IrModule, target: NativeTarget,
    cache: ptr NativeCodeCache = nil): NativeImage
    {.raises: [BackendError].} =
  ## Emits actual IR routine entries separately from the leading wrapper.
  if module.pointerBytes != 8:
    error("Native code requires 64-bit pointers")
  for function in module.functions:
    if not function.directOnly and (function.signature.parameters !=
        @[AddressType, AddressType, AddressType, AddressType] or
        function.signature.returns.len != 0):
      error("Native public entries require four address arguments and no return")
  for host in module.hosts:
    if host.binding < 0:
      error("Native host binding must be nonnegative")
  result.target = target
  case target
  of Arm64Target:
    let image = emitArm64Ir(module, MaxNativeBytes, cache = cache)
    result.offsets = image.offsets
    result.frameBytes = image.frameBytes
    result.wrapperFrameBytes = image.wrapperFrameBytes
    result.bytes = newSeq[byte](image.words.len * 4)
    if image.words.len > 0:
      when cpuEndian == littleEndian:
        copyMem(addr result.bytes[0], unsafeAddr image.words[0], result.bytes.len)
      else:
        for i, word in image.words:
          result.bytes[i * 4] = byte(word and 255)
          result.bytes[i * 4 + 1] = byte((word shr 8) and 255)
          result.bytes[i * 4 + 2] = byte((word shr 16) and 255)
          result.bytes[i * 4 + 3] = byte((word shr 24) and 255)
  of Amd64Target:
    let image = emitAmd64Ir(module, MaxNativeBytes, cache = cache)
    result.bytes = image.bytes
    result.offsets = image.offsets
    result.frameBytes = image.frameBytes
    result.wrapperFrameBytes = image.wrapperFrameBytes
