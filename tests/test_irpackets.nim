import std/[random, strutils]
import nifty/backend/[engine, irchecks, irinterpreters, irpackets, irinlines,
  iroptimizations, memories, context]
import packetfixtures
when defined(windows):
  type Dword {.importc: "DWORD", header: "<windows.h>".} = distinct uint32
  proc virtualAlloc(address: pointer, size: csize_t,
      allocation, protection: uint32): pointer
    {.stdcall, importc: "VirtualAlloc", header: "<windows.h>".}
  proc virtualFree(address: pointer, size: csize_t, kind: uint32): int32
    {.stdcall, importc: "VirtualFree", header: "<windows.h>".}
  proc virtualProtect(address: pointer, size: csize_t, protection: uint32,
      previous: ptr Dword): int32
    {.stdcall, importc: "VirtualProtect", header: "<windows.h>".}

type Entry = proc(context, input, output, count: pointer) {.cdecl, raises: [].}

proc entry(image: NativeImage, code: CodeBuffer, index: int): Entry =
  cast[Entry](cast[uint](code.entry()) + uint(image.offsets[index]))

proc check(identity, inline: bool, binary = false) =
  var module = packetFixture(identity, binary)
  let entries = module.addMaps()
  let before = module.dumpModule()
  doAssert "packet2" in before
  if not identity:
    doAssert "vmul" in before and "vdiv" in before
  if inline:
    discard module.inlineIr()
    module.optimizeIr()
  verifyIr(module)
  # Both targets must emit; execute only the host target.
  for target in NativeTarget:
    let image = emitNative(module, target)
    doAssert image.bytes.len > 0
    when defined(amd64) or defined(arm64):
      const local = when defined(amd64): Amd64Target else: Arm64Target
      if target != local: continue
      var code = initCodeBuffer(image.bytes)
      defer: code.release()
      var ctx: RuntimeContext
      var rng = initRand(67834)
      for count in 0'u64 .. 35:
        for sample in 0 ..< 8:
          var input = newSeq[uint32](int(count) + 2)
          for i in 0 ..< input.len:
            input[i] = if identity: uint32(rng.next() and 0xffffffff'u64)
              else: cast[uint32](float32(rng.rand(10000) - 5000) / 128)
            if sample == 0:
              const Special = [0'u32, 0x80000000'u32, 1'u32, 0x007fffff'u32,
                0x7f800000'u32, 0xff800000'u32, 0x7fc01234'u32, 0xffc05678'u32,
                0x7f801234'u32, 0xff805678'u32, 0x7f7fffff'u32]
              input[i] = Special[i mod Special.len]
          var reference = newSeq[uint32](int(count) + 2)
          for x in reference.mitems: x = 0xdeadbeef'u32
          image.entry(code, entries[0])(ctx.addr, input[1].addr,
            reference[1].addr, unsafeAddr count)
          doAssert reference[0] == 0xdeadbeef'u32 and reference[^1] == 0xdeadbeef'u32
          for index in entries[1 .. 2]:
            var output = newSeq[uint32](int(count) + 2)
            for x in output.mitems: x = 0xdeadbeef'u32
            image.entry(code, index)(ctx.addr, input[1].addr,
              output[1].addr, unsafeAddr count)
            doAssert output == reference, "count=" & $count & " entry=" & $index
          # Verify exact aliasing and overlaps in both directions against scalar order.
          for shift in [-2, -1, 0, 1, 2, 3]:
            var seed = newSeq[uint32](int(count) + 12)
            for i in 0 ..< seed.len: seed[i] = cast[uint32](float32(i) / 17)
            var expected = seed
            image.entry(code, entries[0])(ctx.addr, expected[4].addr,
              expected[4 + shift].addr, unsafeAddr count)
            for index in entries[1 .. 2]:
              var actual = seed
              image.entry(code, index)(ctx.addr, actual[4].addr,
                actual[4 + shift].addr, unsafeAddr count)
              doAssert actual == expected, "alias shift=" & $shift
      # Empty maps must not touch input/output, including nil pointers.
      var empty = 0'u64
      for index in entries:
        image.entry(code, index)(ctx.addr, nil, nil, empty.addr)
      when defined(windows):
        # Put the last element against a no-access page to detect tail overreads
        # and overwrites. Count zero points directly into the guard page.
        const page = 4096
        let region = virtualAlloc(nil, page * 3, 0x3000, 0x04)
        doAssert region != nil
        defer: discard virtualFree(region, 0, 0x8000)
        let guard = cast[pointer](cast[uint](region) + uint(page))
        var old: Dword
        doAssert virtualProtect(guard, page, 0x01, addr old) != 0
        for count in 0'u64 .. 15:
          let source = cast[ptr UncheckedArray[float32]](
            cast[uint](guard) - uint(count * 4))
          for index in entries:
            for i in 0 ..< int(count): source[i] = float32(i + 1)
            image.entry(code, index)(ctx.addr, source, source, unsafeAddr count)
  # Interpreter cross-check includes calls carrying packed bits.
  var plan = prepareInterpreter(module)
  for count in 0'u64 .. 9:
    var input: array[10, float32]
    for i in 0 ..< input.len: input[i] = float32(i) * 0.25'f32
    var outputs: array[3, array[10, uint32]]
    for k, index in entries:
      discard plan.addr.interpret(index, [0'u64, cast[uint64](input.addr),
        cast[uint64](outputs[k].addr), cast[uint64](unsafeAddr count)], nil)
    doAssert outputs[0] == outputs[1] and outputs[0] == outputs[2]

for identity in [false, true]:
  for inline in [false, true]: check(identity, inline)
for inline in [false, true]: check(false, inline, binary = true)

# All-or-nothing rejection of unsupported or effectful call graphs.
for kind in 0 .. 5:
  var module = packetFixture()
  case kind
  of 0: module.functions[2].instructions[2].op = RemainderOp
  of 1:
    let first = int32(module.functions[2].operands.len)
    module.functions[2].operands.add(ValueId(0))
    module.functions[2].instructions[0].op = LoadOp
    module.functions[2].instructions[0].alignment = 1
    module.functions[2].instructions[0].arguments = Span(first: first, count: 1)
    module.functions[2].instructions[0].volatile = true
  of 2: module.functions[2].failureMode = MayFailCall
  of 3:
    module.functions[1].instructions[0].target = 1 # recursion
  of 4: module.functions[2].slots.add(IrSlot(byteCount: 4, alignment: 4))
  else: discard
  let before = module.dumpModule()
  let packet = module.packetizeFloatFunctions(if kind == 5: -1 else: 1)
  doAssert not packet.accepted and packet.reason.len > 0
  doAssert before == module.dumpModule()

echo "Packet functions, four-iteration maps, tails, aliasing, guard pages and rejection passed"

for changed in 0 .. 4:
  var module = packetFixture()
  let start = int(module.functions[0].blocks[2].instructions.first)
  case changed
  of 0: module.functions[0].instructions[start + 3].offset = 4
  of 1: module.functions[0].instructions[start + 5].volatile = true
  of 2: module.functions[0].instructions[3].bits = 8 # stride
  of 3: module.functions[0].instructions[start + 2].offset = 4
  else:
    module.functions[0].instructions[
      module.functions[0].blocks[1].instructions.first].comparison = LessEqualComparison
  let before = module.dumpModule()
  let packet = module.vectorizeFloatMap(0)
  doAssert not packet.accepted
  doAssert module.dumpModule() == before
echo "Canonical loop recognition and dependence refusals passed"
