## Property syntax must go through normal routine checking and lowering.
import std/[strutils, unittest]
import ../src/nifty
import ../src/nifty/[lowering, hotreload]
import ../src/nifty/backend/[engine, irs, irchecks, memories]

const
  Scene = """
import host

object Node =
  token: int

object Vec3 =
  x: int
  y: int
  z: int

func getPosition(n: Node): Vec3 =
  return Vec3(readX(n.token), 20, 30)

proc setPosition(n: Node, v: Vec3) =
  discard writePosition(n.token, v.x, v.y, v.z)

func getParent(n: Node): Node =
  discard n
  return Node(8)
"""
  Scalar = """
object Node =
  slot: 0 .. 10

func getX(n: Node): int =
  return n.slot

proc setX(n: var Node, v: 0 .. 10) =
  n.slot = v
"""

proc rejects(source, message: string) =
  try:
    discard compile(source)
    doAssert false, "expected rejection: " & message
  except ScriptError as error:
    doAssert message in error.msg, error.msg

suite "Object calls sharing builtin names":
  const
    Tree = """
object Node =
  token: int
object Scene =
  root: Node

func add(a: Node, b: Node): Node =
  discard a
  return b

proc remove(a: var Node, b: Node) =
  a.token = b.token
"""
    Game = """
import tree
import vectors
var observed: int
var vector: int
var count: int
thread main() =
  let world = Scene(Node(1))
  let n = world.root.add(Node(42))
  var parent = Node(5)
  parent.remove(n)
  observed = parent.token
  vector = Point(8).add(Point(9)).x
  var list: seq[2, Node]
  list.add(n)
  count = list.len
"""
    Vectors = """
object Point =
  x: int
func add(a: Point, b: Point): Point =
  discard b
  return a
"""

  test "the receiver is checked once and dot calls emit ordinary native calls":
    let source = Tree & """
thread main() =
  let world = Scene(Node(1))
  var items: seq[2, Node]
  items.add(Node(2))
  let n = items.pop().add(world.root)
  var other: Node
  other.remove(n)
"""
    let plain = source.replace("items.pop().add(world.root)", "add(items.pop(), world.root)")
      .replace("other.remove(n)", "remove(other, n)")
    let a = lowerNative(checkedModule(source, "tree.nifty")).module
    let b = lowerNative(checkedModule(plain, "tree.nifty")).module
    for target in [Amd64Target, Arm64Target]:
      check emitNative(a, target).bytes == emitNative(b, target).bytes

  test "mutability is still checked on var parameters and builtin containers":
    rejects(Tree & """
thread main() =
  let root = Node(1)
  root.remove(Node(2))
""", "must be mutable")
    rejects(Tree & """
thread main() =
  let name: string[8] = "hi"
  name.add("!")
""", "cannot mutate immutable")

  for backend in [InterpretScript, AutoScript]:
    test "imported overloads coexist with seq.add and reload " & $backend:
      let store = newMemoryFileStore()
      store.setFile("tree.nifty", Tree)
      store.setFile("vectors.nifty", Vectors)
      store.setFile("main.nifty", Game)
      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("observed").asInt() == 42
      check rt.getGlobal("vector").asInt() == 8
      check rt.getGlobal("count").asInt() == 1
      store.setFile("tree.nifty", Tree.replace("return b", "return a"))
      let stats = hot.checkForChanges()
      check not stats.fullRecompile
      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("observed").asInt() == 1

suite "Nifty properties":
  test "property syntax emits the same code as explicit accessor calls":
    let dotted = Scalar & """

thread main() =
  var n: Node
  n.x = 5
  echo n.x
"""
    let explicit = dotted.replace("n.x = 5", "setX(n, 5)").replace("echo n.x", "echo getX(n)")
    let a = lowerNative(checkedModule(dotted, "props.nifty")).module
    let b = lowerNative(checkedModule(explicit, "props.nifty")).module
    for target in [Amd64Target, Arm64Target]:
      doAssert emitNative(a, target).bytes == emitNative(b, target).bytes

  test "component writes lower to ordinary calls on both native targets":
    const source = staticRead("scripts/properties.nifty")
    let ir = lowerNative(checkedModule(source, "properties.nifty")).module
    verifyIr(ir)
    for target in [Amd64Target, Arm64Target]:
      check emitNative(ir, target).bytes.len > 0

  for backend in [InterpretScript, AutoScript]:
    test "properties use existing union dispatch " & $backend:
      let program = compile("""
object Mesh =
  shown: bool
object Light =
  enabled: bool
type Item = Mesh or Light

func getVisible(m: Mesh): bool =
  return m.shown
func getVisible(l: Light): bool =
  return l.enabled
proc setVisible(m: var Mesh, flag: bool) =
  m.shown = flag
proc setVisible(l: var Light, flag: bool) =
  l.enabled = flag

proc show(item: var Item): bool =
  item.visible = true
  return item.visible

var seen: bool

thread main() =
  var item: Item = Light(false)
  seen = show(item)
""", backend = backend)
      let rt = initRuntime(program)
      discard rt.run()
      check rt.getGlobal("seen").asBool()

    test "an indexed mutable receiver is updated in place once " & $backend:
      let program = compile("""
object Vec3 =
  x: int
  y: int
  z: int

object Node =
  pos: Vec3

object Actor =
  node: Node

func getPosition(n: Node): Vec3 =
  return n.pos

proc setPosition(n: var Node, value: Vec3) =
  n.pos = value

var called: bool
var observed: int

proc pick(): 0 .. 1 =
  if called:
    return 0
  called = true
  return 1

thread main() =
  var actors: array[2, Actor]
  actors[pick()].node.position.y = 123
  observed = actors[1].node.position.y
""", backend = backend)
      let rt = initRuntime(program)
      discard rt.run()
      check rt.getGlobal("observed").asInt() == 123

    test "a value setter sees the original handle if the RHS changes it " & $backend:
      let program = compile("""
object Node =
  token: int

object Point =
  x: int

var current: Node
var observed: int

func getPosition(n: Node): Point =
  return Point(n.token)

proc setPosition(n: Node, v: Point) =
  discard v
  observed = n.token

proc replaceNode(): int =
  current = Node(2)
  return 42

thread main() =
  current = Node(1)
  current.position.x = replaceNode()
""", backend = backend)
      let rt = initRuntime(program)
      discard rt.run()
      check rt.getGlobal("observed").asInt() == 1

    test "imported handle properties evaluate once in order " & $backend:
      var calls: seq[int64]
      var host = initHost(allowImports = true)
      host.addQuery("readX", 1, proc(args: openArray[int64]): int64 =
        calls.add(args[0])
        10)
      host.addFunction("choose", 0, proc(args: openArray[int64]): int64 =
        calls.add(100)
        7)
      host.addFunction("nextX", 0, proc(args: openArray[int64]): int64 =
        calls.add(200)
        500)
      host.addFunction("writePosition", 4, proc(args: openArray[int64]): int64 =
        calls.add(args)
        0)
      host.addModule("scene", Scene)
      let program = compile("""
import scene

thread main() =
  let node = Node(1)
  node.position = Vec3(2, 3, 4)
  Node(choose()).position.x = nextX()
  discard node.parent.position.x
""", host, backend = backend)
      when NativeSupported:
        if backend == AutoScript:
          check program.backend() != InterpretScript
      discard initRuntime(program).run()
      check calls == @[1'i64, 2, 3, 4, 100, 7, 200, 7, 500, 20, 30, 8]

    test "real fields win and var setters update the original " & $backend:
      let program = compile(Scalar & """

object Point =
  x: int

func getX(p: Point): int =
  return 99

proc setX(p: var Point, v: int) =
  p.x = 99

var a: int
var b: int

thread main() =
  var n: Node
  n.x = 5
  a = n.x
  var point: Point
  point.x = 6
  b = point.x
""", backend = backend)
      let rt = initRuntime(program)
      discard rt.run()
      check rt.getGlobal("a").asInt() == 5
      check rt.getGlobal("b").asInt() == 6

    test "reloading a caller keeps all accessor overloads from one import " & $backend:
      let store = newMemoryFileStore()
      store.setFile("scene.nifty", Scalar & """

object Camera =
  node: Node

func getX(c: Camera): int =
  return c.node.x

proc setX(c: var Camera, v: 0 .. 10) =
  c.node.x = v
""")
      const caller = """
import scene
var observed: int
proc update() =
  var camera: Camera
  camera.x = 2
  observed = camera.x
thread main() =
  update()
"""
      store.setFile("main.nifty", caller)
      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      for value in 3 .. 5:
        store.setFile("main.nifty", caller.replace("x = 2", "x = " & $value))
        let stats = hot.checkForChanges()
        check stats.recompiledDefs == 1
        check not stats.fullRecompile
        check hot.syncRuntime(rt)
        discard rt.run()
        check rt.getGlobal("observed").asInt() == value

    test "hot reload of an imported setter " & $backend:
      let store = newMemoryFileStore()
      store.setFile("scene.nifty", Scalar)
      store.setFile("main.nifty", """
import scene

var resultValue: int

thread main() =
  var n: Node
  n.x = 4
  resultValue = n.x
""")
      let hot = initHotProgram("main.nifty", store.provider(),
        host = initHost(allowImports = true), backend = backend)
      let rt = initRuntime(hot.program)
      discard rt.run()
      check rt.getGlobal("resultValue").asInt() == 4
      store.setFile("scene.nifty", Scalar.replace("n.slot = v", "discard v\n  n.slot = 7"))
      let stats = hot.checkForChanges()
      check stats.recompiledDefs == 1
      when NativeSupported:
        if backend == AutoScript:
          # An inlined setter also invalidates the caller's machine code.
          when defined(niftyNoScriptInlining) or defined(niftyNoScriptLocalOptimization):
            check stats.nativeCacheMisses == 1
          else:
            check stats.nativeCacheMisses == 2
      check hot.syncRuntime(rt)
      discard rt.run()
      check rt.getGlobal("resultValue").asInt() == 7
      store.setFile("scene.nifty", Scalar.replace("v: 0 .. 10", "v: 0 .. 3"))
      expect ScriptError:
        discard hot.checkForChanges()

  test "an indirect setter invalidates global range proofs":
    rejects("""
object Node =
  token: int

var index: 0 .. 2

proc setVisible(n: Node, flag: bool) =
  index = 2

proc hide(n: Node) =
  n.visible = false

thread main() =
  index = 1
  hide(Node(1))
  let values = [10, 20]
  discard values[index]
""", "cannot prove index")

  test "property assignments obey mutability, range, type and purity checks":
    let start = Scalar & "\nthread main() =\n  "
    rejects(start & "let n = Node(1)\n  n.x = 2\n", "must be mutable")
    rejects(start & "var n: Node\n  n.x = 11\n", "cannot prove argument 2")
    rejects(start & "var n: Node\n  n.x = true\n", "argument 2 of 'setX'")
    rejects(start & "var n: Node\n  n.missing = 1\n", "has no field 'missing'")
    rejects(Scalar & """

func bad(n: Node): int =
  var local = n
  local.x = 2
  return local.x

thread main() =
  discard bad(Node(0))
""", "can only call other funcs")

  test "a getter alone does not make a writable field":
    let parents = Scalar & """

func getParent(n: Node): Node =
  return n

thread main() =
  var n: Node
"""
    rejects(parents & "  n.parent.slot = 1\n", "cannot assign to this expression")
    rejects(parents & "  n.parent = Node(0)\n", "property 'parent' is read-only")
    rejects(parents & "  n.parent()\n", "'.parent()' needs")

  test "write-only properties accept whole writes and reject reads":
    let scene = Scalar & """

proc setVisible(n: var Node, flag: bool) =
  if flag:
    n.slot = 1
  else:
    n.slot = 0

thread main() =
  var n: Node
  n.visible = true
  n.x = clamp(n.x, 0, 10)
"""
    discard compile(scene)
    rejects(scene & "  discard n.visible\n", "property 'visible' is write-only")

  test "ambiguous imported accessors report the source name":
    var host = initHost(allowImports = true)
    for name in ["first", "second"]:
      host.addModule(name, "func getVisible(node: $T): bool =\n  return true\n")
    try:
      discard compile("""
import first
import second
object Node =
  token: int
thread main() =
  discard Node(1).visible
""", host)
      doAssert false, "ambiguous getter accepted"
    except ScriptError as error:
      check "ambiguous imported name 'getVisible'" in error.msg

  test "a getter must produce a value even in discard":
    rejects(Scalar & """

proc getVisible(n: Node) =
  discard n.slot

thread main() =
  discard Node(0).visible
""", "must return a value")

  test "a property cannot lend a writable reference to a temporary":
    rejects(Scalar & """

proc adjust(value: var int) =
  value = 0

thread main() =
  let n = Node(1)
  adjust(n.x)
""", "must be a variable")
