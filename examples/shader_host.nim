## A minimal material registry for the embedded Nifty example.
## Replace the registration loop with the renderer's shader compiler.
import std/tables
import nifty/scripting

proc main() =
  const source = staticRead("shader.nifty")
  var materials: Table[int64, set[ShaderStage]]
  var host = initHost(defines = @["embedded", "FOAM"])
  var binds = 0
  host.addFunction("bindMaterial", [IntValue], VoidValue,
    proc(args: openArray[Value]): Value =
      let id = args[0].asInt
      doAssert materials[id] == {shaderVertex, shaderFragment}
      inc binds
      echo "Selected material ", id)

  let program = compile(source, host, filename = "shader.nifty",
    backend = AutoScript)
  echo "Gameplay backend ", program.backend
  for shader in program.shaders:
    echo shader.name, " ", shader.stage, " (", shader.source.len, " GLSL bytes)"
    materials.mgetOrPut(shader.id, {}).incl shader.stage

  let game = initRuntime(program)
  discard game.run()
  game.restart()
  discard game.run()
  doAssert binds == 1

main()
