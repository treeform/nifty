## Build from a fresh Polyworld tmp directory with its dependency configuration.
## Executes unchanged game files through Polyworld's sandboxed VM, without GPU,
## audio playback, or voice-service pumping. Timed intervals exclude validation.
import std/[os, json, monotimes, times, strutils, sha1]
import polyworld/[niftyvm, niftygraph]
import vmath
from windy/common import KeyUp, KeyRight, KeySpace, KeyEnter, MouseLeft

doAssert paramCount() >= 5, "GAME POLICY OUTPUT WARMUP FRAMES [idle|activity|gota-match]"
let game = paramStr(1)
let policy = paramStr(2)
let output = paramStr(3)
let warmup = parseInt(paramStr(4))
let frames = parseInt(paramStr(5))
let scenario = if paramCount() > 5: paramStr(6) else: "activity"
putEnv("NIFTY_SIMD_POLICY", policy)
var report = %*{"game": game, "policy": policy, "warmup": warmup,
  "frames": frames, "scenario": scenario, "metric": "sandboxed CPU frame; excludes GPU/presentation",
  "ok": false}
try:
  let start = getMonoTime()
  let vm = initNiftyVm(game)
  defer: vm.close()
  let loaded = getMonoTime()
  vm.graphics.viewport = ivec2(1280, 720)
  var ui: seq[string]
  vm.graph.overlayImage = proc(name: string, x, y: int) = ui.add(name & ":" & $x & ":" & $y)
  vm.graph.overlayText = proc(font, label: string, x, y: int) = ui.add(font & label & $x & ":" & $y)
  vm.graph.overlayLabel = proc(font, label: string, x, y: int, r, g, b: uint8) =
    ui.add(font & label & $x & ":" & $y & ":" & $r & ":" & $g & ":" & $b)
  var samples = newJArray()
  var allFrames = newJArray()
  var digests: seq[string]
  var firstNs: int64
  var totalDraws: int64
  for frame in 0 ..< 1 + warmup + frames:
    ui.setLen(0)
    var input = FrameInput(frameIndex: int64(frame), dtMilli: 16, timeMilli: int64(frame)*16)
    if scenario in ["activity", "gota-match"] and frame > 0:
      if frame mod 120 < 90: input.down.incl(KeyUp); input.keyUp = 1
      if frame mod 240 < 60: input.down.incl(KeyRight); input.keyRight = 1
      if frame == 10: input.pressed.incl(KeyEnter)
      if frame mod 180 == 10: input.pressed.incl(KeySpace); input.keyJump = 1
    if scenario == "gota-match" and frame in [20, 21, 40, 41]:
      # Click the unchanged setup UI: fill empty seats, then Start Game.
      let wide = int(vm.graph.canvas.viewport.x)
      let tall = int(vm.graph.canvas.viewport.y)
      doAssert wide * 10 >= tall * 13 and wide > 0
      let left = (wide - 1514) div 2 + 32
      let panel = max(712, max(970, tall) - 260)
      let x = if frame < 30: left + 626 else: left + 1325
      let y = if frame < 30: 150 + panel - 144 else: 150 + panel + 52
      vm.graph.pointerX = x * 1280 div wide
      vm.graph.pointerY = y * 720 div tall
      if frame in [20, 40]:
        input.down.incl(MouseLeft)
        input.pressed.incl(MouseLeft)
    let before = getMonoTime()
    vm.step(input)
    let elapsed = inNanoseconds(getMonoTime() - before)
    allFrames.add(%elapsed)
    if frame == 0: firstNs = elapsed
    elif frame > warmup: samples.add(%elapsed)
    # A deterministic observable command trace, not a claim of pixel validation.
    digests.add($secureHash($vm.scene & $vm.graphics.placements & $ui &
      $vm.graph.canvas.commands & $vm.graph.canvas.strings & $vm.graph.canvas.kept))
    totalDraws += vm.scene.commands.len
  report["loadNs"] = %inNanoseconds(loaded - start)
  report["compileMillis"] = %vm.compileMillis
  report["firstFrameNs"] = %firstNs
  report["startupNs"] = %(inNanoseconds(loaded - start) + firstNs)
  report["frameNs"] = samples
  report["allFrameNs"] = allFrames
  report["traceSha1"] = %($secureHash(digests.join("\n")))
  report["frameDigests"] = %digests
  report["totalDrawCommands"] = %totalDraws
  report["lastDrawCommands"] = %vm.scene.commands.len
  report["lastCanvasCommands"] = %vm.graph.canvas.commands.len
  var labels: seq[string]
  for command in vm.graph.canvas.commands:
    if command.kind in {CanvasLabel, CanvasText, CanvasEntry}:
      labels.add(vm.graph.uiText(command.text))
  report["lastCanvasLabels"] = %labels
  report["lastPeakMemory"] = %vm.lastPeakMemory
  report["title"] = %vm.bundle.manifest.title
  report["ok"] = %true
except CatchableError as e:
  report["error"] = %e.msg
writeFile(output, pretty(report) & "\n")
echo $report
if not report["ok"].getBool(): quit(2)
