import std/[os, osproc, strutils, tempfiles, unittest]
import ../src/nifty
import ../src/nifty/hotreload
from ../src/nifty/glsltypes import gVec3, gSampler2D, gImageRGBA, gFloat

const
  Ripple = staticRead("../examples/shader.nifty")
  Tint = """
shader tint:
  proc fragment(color: var Vec4, uv: Vec2, tintColor: Uniform[Vec3]) =
    let p = uv.yx - vec2(0.5)
    var rgb: Vec3
    rgb.xy = p
    rgb.z = p.length
    color = vec4(rgb * tintColor, 1.0)
"""
  Game = """
var score: 0 .. 99
thread main() =
  if score == 0:
    install(tint.id)
  if score < 99:
    score += 1
"""

proc rejects(src, reason: string) =
  try:
    discard compileShaders(src, "bad.nifty")
    doAssert false, "should have rejected: " & reason
  except NiftyError as e:
    check "bad.nifty:" in e.msg
    check reason in e.msg

suite "Nifty embedded shaders":
  test "numeric updates use compound syntax, including vectors":
    const source = """
shader updates:
  proc fragment(color: var Vec4) =
    var i = 9
    i += 3
    i -= 2
    i *= 2
    i /= 4
    i %= 3
    var rgb = vec3(2.0)
    rgb *= 2
    rgb.x += float32(i)
    color = vec4(rgb, 1)
"""
    let emitted = compileShaders(source)[0].source
    for op in ["+=", "-=", "*=", "/=", "%="]:
      check op in emitted
    rejects(source.replace("i += 3", "i = i + 3"), "numeric self-update must use '+='")
    rejects(source.replace("rgb *= 2", "rgb = rgb * 2"), "numeric self-update must use '*='")
    rejects(source.replace("i += 3", "let flag = true\n    flag += true"), "read-only")

  test "uniform reflection uses declared types and stable parameter order":
    let source = """
shader surface:
  proc vertex(time: Uniform[float32], position: Vec3) =
    gl_Position = vec4(position * time, 1)
  proc fragment(color: var Vec4, tex: Uniform[Sampler2D], steps: Uniform[array[6, Vec3]],
                time: Uniform[float32]) =
    color = texture(tex, steps[0].xy) * time
"""
    let stages = compileShaders(source)
    check stages[0].uniforms.len == 1
    check stages[0].uniforms[0].kind == gFloat
    let fields = stages[1].uniforms
    check fields.len == 3
    check fields[0].name == "tex" and fields[0].kind == gSampler2D
    check fields[1].name == "steps" and fields[1].kind == gVec3
    check fields[1].arrayLen == 6 and fields[0].arrayLen == 0
    check fields[2] == stages[0].uniforms[0]
    check fields[2].binding == -1

  for backend in [InterpretScript, AutoScript]:
    test "game and material compile together, setup passes a scalar ID once " & $backend:
      var host = initHost()
      var installed: seq[int64]
      host.addFunction("install", [IntValue], VoidValue,
        proc(args: openArray[Value]): Value =
          installed.add args[0].asInt())
      let program = compile(Tint & Game, host, backend = backend)
      check program.shaders.len == 1
      let shader = program.shaders[0]
      check shader.name == "tint"
      check shader.stage == shaderFragment
      check "uniform vec3 tintColor;" in shader.source
      check "length(" in shader.source
      check ".xy =" in shader.source
      when defined(amd64) and defined(windows):
        if backend == AutoScript: check program.backend == Amd64Script
      let rt = initRuntime(program)
      discard rt.run()
      rt.restart()
      discard rt.run()
      check rt.getGlobal("score").asInt == 2
      check installed == @[shader.id]

  test "shader strings can also be passed to a string-capable host":
    var host = initHost()
    var uploaded = ""
    host.addFunction("install", [StringValue], VoidValue,
      proc(args: openArray[Value]): Value =
        uploaded = args[0].asString())
    let program = compile(Tint & Game.replace("tint.id", "tint.fragment"), host)
    discard initRuntime(program).run()
    check uploaded == program.shaders[0].source

  test "host features and shader-only edits preserve native code and live state":
    var host = initHost(defines = @["FOAM", "glslES"])
    var installed: int64
    host.addFunction("install", [IntValue], VoidValue,
      proc(args: openArray[Value]): Value =
        installed = args[0].asInt())
    let store = newMemoryFileStore()
    let game = Game.replace("install(tint.id)", "when defined(FOAM):\n      install(ripple.id)")
    let source = Ripple.split("when defined(embedded)")[0] & game
    store.setFile("main.nifty", source)
    let hot = initHotProgram("main.nifty", store.provider(), host)
    let rt = initRuntime(hot.program)
    discard rt.run()
    check installed == hot.program.shaders[0].id
    check hot.program.shaders[1].source.startsWith("#version 300 es")
    check "smoothstep(" in hot.program.shaders[1].source
    let edited = source.replace("0.6, 0.9", "0.5, 0.8")
    store.setFile("main.nifty", edited)
    let change = hot.checkForChanges()
    when defined(windows) and defined(amd64):
      check hot.program.backend == Amd64Script
    if hot.program.backend != InterpretScript:
      check change.nativeCacheHits > 0
      check change.nativeCacheMisses == 0
    check hot.syncRuntime(rt)
    check hot.program.shaders[1].id == installed
    check "smoothstep(0.5, 0.8" in hot.program.shaders[1].source
    let paused = edited.replace("score += 1", "score += 0")
    check paused != edited
    store.setFile("main.nifty", paused)
    check not hot.checkForChanges().fullRecompile
    check hot.syncRuntime(rt)
    discard rt.run()
    check rt.getGlobal("score").asInt == 1

  test "vmath constructors, swizzles, UFCS, constants and matrix identity":
    let src = """
shader basis:
  proc vertex(pos: Attribute[Vec3], normal: Vec3, n: var Vec3) =
    gl_Position = mat4() * vec4(pos, 1)
    n = normal.normalize
  proc fragment(n: Vec3, color: var Vec4) =
    var p = vec3(n.xy)
    p.z = n[2]
    let d = p.dist(vec3())
    if d < 0.01:
      discardFragment()
    let k = if gl_FrontFacing: 1.0 else: -1.0
    color = vec4(p * k, 1.0)
"""
    let pair = compileShaders(src)
    check "mat4(1.0)" in pair[0].source
    check "normalize(normal)" in pair[0].source
    check "distance(" in pair[1].source
    check "vec3(n.xy, 0.0)" in pair[1].source
    check "discard;" in pair[1].source
    check "gl_FrontFacing ?" in pair[1].source

  test "float and bool constants act as literals":
    const source = """
shader constants:
  const Pi = 3.5
  const Low = -Pi / 2.0
  const Steps = 3
  const Bright = true
  proc fragment(color: var Vec4) =
    const Tau = Pi * 2.0
    var sum = Tau - Low
    for i in 0 ..< Steps:
      sum += Pi
    if Bright:
      color = vec4(sum)
    else:
      color = vec4(0.0)
"""
    let emitted = compileShaders(source)[0].source
    check "= 7.0;" in emitted
    check "(-1.75)" in emitted
    check "+= 3.5;" in emitted
    check "if (true)" in emitted
    rejects(source.replace("Steps = 3", "Steps = [3]"), "shaders support only")

  test "stage and user defines are scoped to the right compilation":
    let stages = compileShaders(Ripple, defines = @["FOAM"])
    check stages.len == 2
    check stages[0].id == stages[1].id
    check stages[0].id > 0
    check stages[0].stage == shaderVertex
    check "uniform mat4 mvp;" in stages[0].source
    check "gl_Position = " in stages[0].source
    check "out vec2 texCoord;" in stages[0].source
    check "sin(" notin stages[0].source
    check "in vec2 texCoord;" in stages[1].source
    check "texCoord * 2.0" in stages[1].source
    check "#define FOAM 1" in stages[1].source
    check "smoothstep(" in stages[1].source
    check "smoothstep(" notin compileShaders(Ripple)[1].source
    check "smoothstep(" in compileToC(Ripple, "game.nifty", defines = @["FOAM"])
    let src = """
shader scoped:
  proc fragment(color: var Vec4) =
    when defined(glsl) and defined(fragment) and not defined(vertex):
      color = vec4(1.0)
    else:
      echo "wrong stage"
when defined(glsl):
  invalid
thread main() =
  echo scoped.fragment
"""
    check compile(src).shaders.len == 1

  test "module imports and reload keep shaders and live game state together":
    let store = newMemoryFileStore()
    store.setFile("material.nifty", Tint)
    let gameText = "import material\nvar score: int\nthread main() =\n  score = 5\n  echo material.tint.fragment\n"
    store.setFile("main.nifty", gameText)
    let hot = initHotProgram("main.nifty", store.provider())
    let rt = initRuntime(hot.program)
    discard rt.run()
    check hot.program.shaders[0].file == "material.nifty"
    store.setFile("main.nifty", gameText.replace("= 5", "= 6"))
    check not hot.checkForChanges().fullRecompile
    check hot.program.shaders.len == 1
    let before = hot.program
    store.setFile("material.nifty", Tint.replace("uv.yx", "uv.zx"))
    expect ScriptError: discard hot.checkForChanges()
    check hot.program == before
    store.setFile("material.nifty", Tint.replace("uv.yx", "uv.xy"))
    discard hot.checkForChanges()
    check hot.program.shaders[0].id == before.shaders[0].id
    check hot.syncRuntime(rt)
    check rt.getGlobal("score").asInt == 5
    var outText = ""
    discard rt.run(proc(s: string) = outText.add s)
    check outText.strip == hot.program.shaders[0].source.strip
    check "uv.xy" in outText
    check rt.getGlobal("score").asInt == 6

  test "reject unsafe or unsupported shader code at its Nifty source":
    rejects(Tint.replace("uv.yx", "uv.zx"), "swizzle")
    rejects(Tint.replace("rgb.xy =", "rgb.xx ="), "swizzle")
    rejects(Tint.replace("rgb.xy =", "uv.xy ="), "read-only")
    rejects(Tint.replace("rgb.xy =", "tintColor.xy ="), "read-only")
    rejects(Tint.replace("p.length", "p.xy"), "float")
    rejects(Tint.replace("p.length", "unknown(p)"), "unknown")
    rejects(Tint.replace("p.length", "gl_Position.x"), "gl_Position")
    rejects(Tint.replace("rgb.z = p.length", "echo p"), "EchoStmt")
    rejects(Tint.replace("rgb.z = p.length",
      "while p.x > 0.0 max 4:\n      rgb.z += p.length"), "no while loops; use 'for")
    rejects(Tint.replace("rgb.z = p.length", "while p.x > 0.0 max 4:\n" &
      "      rgb.z += p.length\n    else:\n      rgb.z = 0.0"), "no loop 'else:'")
    rejects(Tint.replace("p.length", "p[2]"), "index")
    rejects(Tint.replace("p.length", "score"), "score")
    rejects(Ripple.replace("texCoord: Vec2, time", "texCoord: Vec3, time")
      .replace("texCoord *", "texCoord.xy *").replace("albedo, texCoord)", "albedo, texCoord.xy)"), "texCoord")
    rejects(Ripple.replace("return height / float32(Waves)", "return wave(p, time)"), "recurs")
    rejects(Ripple.replace("gl_Position =", "position ="), "read-only")
    rejects(Tint & "thread main() =\n  echo tint.vertex\n", "no vertex")
    rejects(Tint & Tint, "duplicate")
    rejects(Tint.replace("p.length", "1e99"), "float32")
    rejects(Tint.replace("color = vec4", "let unused = vec4"), "output")
    rejects(Ripple.replace("gl_Position =", "let pos ="), "gl_Position")
    expect NiftyError: discard compileShaders(Tint, defines = @["FOAM\n#error injected"])
    expect NiftyError: discard compileShaders(Tint, defines = @["glsl330", "glslES"])

  test "validate and link the generated pair when glslang is installed":
    let validator = findExe("glslangValidator")
    if validator == "":
      skip()
    else:
      let dir = createTempDir("nifty_glsl_", "")
      defer: removeDir(dir)
      for defines in [newSeq[string](), @["FOAM"], @["glslES", "FOAM"], @["glsl330"]]:
        let pair = compileShaders(Ripple, defines = defines)
        let vert = dir / "ripple.vert"
        let frag = dir / "ripple.frag"
        writeFile(vert, pair[0].source)
        writeFile(frag, pair[1].source)
        let linked = execCmdEx(quoteShellCommand(@[validator, "-l", vert, frag]))
        checkpoint linked.output
        check linked.exitCode == 0

  test "shared shader helpers, stage parameters and inout arguments":
    let src = """
shaderlib quad:
  proc vertex(p: Vec2, uv: var Vec2) =
    uv = p
    gl_Position = vec4(p, 0, 1)
shader first:
  include quad
  proc multiply(color: var Vec3) =
    color *= texture(tex, uv).rgb
  proc fragment(uv: Vec2, tex: Uniform[Sampler2D], color: var Vec4) =
    var rgb = vec3(1)
    multiply(rgb)
    color = vec4(rgb, 1)
shader second:
  include quad
  proc fragment(uv: Vec2, color: var Vec4) =
    color = vec4(uv, 0, 1)
"""
    let stages = compileShaders(src)
    check stages.len == 4
    check "inout vec3" in stages[1].source
    check "texture(tex, uv)" in stages[1].source
    check stages[0].source == stages[2].source
    rejects(src.replace("var rgb", "let rgb"), "read-only")
    rejects(src.replace("include quad", "include absent"), "unknown shader library")

  test "large shader signatures retain per-expression limits":
    var params = ""
    for i in 0 ..< 48: params.add "u" & $i & ": Uniform[float32], "
    let source = Tint.replace("color: var", params & "color: var") & "thread main() =\n  echo tint.id\n"
    check compile(source, initHost()).shaders.len == 1
    expect ScriptError:
      discard compile(source.replace("p.length", "1.0" & " + 1.0".repeat(130)), initHost())

  test "compute resources, shared memory and stage restrictions":
    let src = """
shader work:
  const workgroupX = 16
  const bindingData = 1
  const bindingDest = 2
  var tile: array[16, Vec4]
  proc compute(data: ReadBuffer[Vec4], dest: Uniform[ImageRGBA16FArray]) =
    let i = int(gl_LocalInvocationID.x)
    tile[i] = data[i]
    barrier()
    imageStore(dest, ivec3(gl_GlobalInvocationID), tile[i])
"""
    let stages = compileShaders(src)
    check stages.len == 1
    check stages[0].stage == shaderCompute
    check stages[0].uniforms.len == 1
    check stages[0].uniforms[0].kind == gImageRGBA
    check stages[0].uniforms[0].binding == 2
    check "local_size_x = 16" in stages[0].source
    check "shared vec4 tile[16]" in stages[0].source
    check "binding = 2" in stages[0].source
    let program = compile(src & "thread main() =\n  echo work.compute\n", initHost())
    var output = ""
    discard initRuntime(program).run(proc(s: string) = output.add s)
    check output.strip == stages[0].source.strip
    let validator = findExe("glslangValidator")
    if validator != "":
      let dir = createTempDir("nifty_compute_", "")
      defer: removeDir(dir)
      let path = dir / "work.comp"
      writeFile(path, stages[0].source)
      let linked = execCmdEx(quoteShellCommand(@[validator, "-l", path]))
      checkpoint linked.output
      check linked.exitCode == 0
    rejects(src.replace("ReadBuffer", "WriteBuffer"), "write-only")
    rejects(src.replace("tile[i] = data[i]", "data[i] = tile[i]"), "read-only")
    rejects(src.replace("workgroupX = 16", "workgroupX = 0"), "workgroup")
    rejects(src.replace("bindingDest", "bad"), "bindingDest")
    expect NiftyError: discard compileShaders(src, defines = @["glslES"])
    expect NiftyError: discard compileShaders(src, defines = @["NIFTY_COMPUTE"])
    rejects(src & "  proc vertex() =\n    gl_Position = vec4(1)\n", "mix")
    check compileShaders(Tint.replace("tintColor", "compute"))[0].stage == shaderFragment

  test "case lowers to an if chain and enums are refused":
    const source = """
shader cases:
  const Soft = 2
  func pick(kind: int): float32 =
    case kind
    of 0, Soft: return 0.5
    of 4 .. 6: return 1.0
    else: return 0.0
  proc fragment(color: var Vec4, mode: Uniform[int]) =
    let shade = (case mode of 1: 0.25 of 2 ..< 5: 0.75 else: pick(mode))
    color = vec4(shade)
"""
    let emitted = compileShaders(source)[0].source
    check "int nifty_vniftyCase1 = nifty_vkind;" in emitted
    check "if (((nifty_vniftyCase1 == 0) || (nifty_vniftyCase1 == 2))) {" in emitted
    check "((nifty_vniftyCase1 >= 4) && (nifty_vniftyCase1 <= 6))" in emitted
    check "(mode == 1) ? 0.25" in emitted
    rejects(source.replace("of 4 .. 6", "of 2 .. 6"), "duplicate shader case label")
    rejects(source.replace("    else: return 0.0\n", ""), "a shader case needs else")
    rejects("shader bad:\n  enum Mode =\n    Hard\n" &
      "  proc fragment(color: var Vec4) =\n    color = vec4(1.0)\n",
      "enums are not supported in shaders")
