import std/random
import nifty/backend/[irs, irpackets, irchecks, irinterpreters, irinlines,
  iroptimizations, engine, context, memories]
import packetbranchfixtures

const Special = [0'u32, 0x80000000'u32, 0x3f800000'u32, 0xbf800000'u32,
  0x7f800000'u32, 0xff800000'u32, 0x7fc01234'u32, 0xffc05678'u32,
  0x7f801234'u32, 0xff805678'u32, 1'u32, 0x80000001'u32]

for mode in 0 .. 2:
  for comparison in IrComparison:
    for inline in [false, true]:
      var module = branchFixture(mode, comparison)
      let packet = module.packetizeFloatFunctions(1)
      doAssert packet.accepted, packet.reason
      doAssert module.functions[packet.entry].blocks.len == 1
      let map = module.functions.len
      module.functions.add(floatMap(1, packet.entry, MaskedPacketTail))
      if inline:
        discard module.inlineIr()
        module.optimizeIr()
      verifyIr(module)
      var interpreter = prepareInterpreter(module)
      var rng = initRand(17111)
      for sample in 0 ..< 200:
        let
          a = if sample < Special.len * Special.len:
              Special[sample div Special.len]
            else: uint32(rng.next() and 0xffffffff'u64)
          b = if sample < Special.len * Special.len:
              Special[sample mod Special.len]
            else: uint32(rng.next() and 0xffffffff'u64)
          expectedA = interpreter.addr.interpret(1, [0'u64, uint64(a)], nil)[0]
          expectedB = interpreter.addr.interpret(1, [0'u64, uint64(b)], nil)[0]
          actual = interpreter.addr.interpret(packet.entry,
            [0'u64, uint64(a) or (uint64(b) shl 32)], nil)[0]
        doAssert actual == (expectedA or (expectedB shl 32)),
          "interpreter mode=" & $mode & " comparison=" & $comparison & " sample=" & $sample
      for target in NativeTarget:
        let image = emitNative(module, target)
        doAssert image.bytes.len > 0
        when defined(amd64) or defined(arm64):
          const local = when defined(amd64): Amd64Target else: Arm64Target
          if target != local: continue
          var code = initCodeBuffer(image.bytes)
          defer: code.release()
          type Entry = proc(context, input, output, count: pointer) {.cdecl, raises: [].}
          let scalar = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[0]))
          let vector = cast[Entry](cast[uint](code.entry()) + uint(image.offsets[map]))
          var ctx: RuntimeContext
          for count in 0'u64 .. 9:
            for sample in 0 ..< 24:
              var input: array[11, uint32]
              for i in 0 ..< input.len:
                input[i] = if sample < 12: Special[(sample + i) mod Special.len]
                  else: uint32(rng.next() and 0xffffffff'u64)
              var expected, actual: array[11, uint32]
              for i in 0 ..< expected.len:
                expected[i] = 0xdeadbeef'u32
                actual[i] = 0xdeadbeef'u32
              scalar(ctx.addr, input[1].addr, expected[1].addr, unsafeAddr count)
              vector(ctx.addr, input[1].addr, actual[1].addr, unsafeAddr count)
              doAssert expected == actual, "native mode=" & $mode &
                " comparison=" & $comparison & " count=" & $count & " sample=" & $sample

for mode in [3, 4]:
  var module = branchFixture(mode)
  let before = module.dumpModule()
  let packet = module.packetizeFloatFunctions(1)
  doAssert not packet.accepted and packet.reason.len > 0
  doAssert module.dumpModule() == before

echo "Divergent branches, nested joins, early returns, boolean phis, special floats and refusals passed"
