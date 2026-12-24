## Updates use existing numeric proofs and evaluate each target only once.
import std/strutils
import ../src/nifty
import ../src/nifty/lowering
import ../src/nifty/backend/[engine, irchecks]

proc rejects(source, message: string) =
  try:
    discard checkedModule(source, "updates.nifty")
    raise newException(AssertionDefect, "accepted invalid update: " & message)
  except NiftyError as e:
    doAssert message in e.msg, e.msg

proc inMain(body: string): string =
  "thread main() =\n" & body.indent(2) & "\n"

for op in ["+", "-", "*", "/", "%"]:
  rejects(inMain("var i: 0 .. 100 = 10\ni = i " & op & " 2\necho i"),
    "numeric self-update must use '" & op & "='")
  rejects(inMain("var i: 0 .. 100 = 10\ni = (i " & op & " 2)\necho i"),
    "numeric self-update must use '" & op & "='")
  rejects(inMain("var values: array[2, float64]\nvalues[0] = values[0] " &
    op & " 2.0\necho values[0]"),
    if op == "%": "not defined for floats" else: "numeric self-update must use")

rejects(inMain("let i = 1\ni += 1"), "immutable")
rejects(inMain("var i: uint8 = 255\ni += 1\necho i"), "cannot prove")
rejects(inMain("var i: int = 9223372036854775807\ni += 1\necho i"), "overflow")
rejects(inMain("var i = 1\ni /= 0\necho i"), "zero")
rejects(inMain("var i = 1\ni %= 0\necho i"), "zero")
rejects(inMain("var i: float64 = 1.0\ni %= 2.0\necho i"), "not defined for floats")
rejects(inMain("var i: bool\ni += true\necho i"), "requires numeric operands")
rejects(inMain("var a: set[0 .. 5]\nvar b: set[0 .. 5]\na += b\necho a.len"),
  "requires numeric operands")
rejects(inMain("var i: int?\ni += 1\necho i"), "before proving it has a value")
rejects(inMain("for i in 0 ..< 2:\n  i += 1"), "immutable")
rejects(inMain("var scores: table[0 .. 3, float64]\nscores[0] += 1.0"), "key is present")
rejects("object Item =\n  value: float64\n" &
  inMain("var item: Item\nitem.value = item.value + 1.0"), "must use '+='")
rejects("""
object Item =
  stored: float64
func getValue(item: Item): float64 =
  return item.stored
thread main() =
  var item: Item
  item.value += 1.0
""", "read-only")
rejects("""
object Item =
  stored: float64
proc setValue(item: var Item, value: float64) =
  item.stored = value
thread main() =
  var item: Item
  item.value += 1.0
""", "write-only")

# Do not reassociate arithmetic or treat set union as a numeric update.
discard checkedModule(inMain("""var i: 0 .. 100 = 2
i = 1 + i
i = i * 2 + 1
echo i
var a: set[0 .. 5]
var b: set[0 .. 5]
b.incl(1)
a = a + b
echo a.len"""), "updates.nifty")
discard checkedModule(inMain("var value: int? = 1\nvalue += 1\necho value"),
  "updates.nifty")

rejects("""
proc clear(data: var seq[float64]): float64 =
  data.clear()
  return 1.0
thread main() =
  var data: seq[float64]
  discard data.add(1.0)
  if data.len > 0:
    data[0] += clear(data)
""", "cannot modify")

rejects("""
object Row =
  values: array[2, float64]
proc clear(rows: var seq[Row]): 0 .. 1 =
  rows.clear()
  return 0
proc update(rows: var seq[Row], index: 0 .. 2) =
  if index < rows.len:
    rows[index].values[clear(rows)] += 1.0
thread main() =
  var rows: seq[Row]
  update(rows, 0)
""", "index")

const fixture = staticRead("scripts/compound_assignments.nifty")
let module = checkedModule(fixture, "updates.nifty")
let plan = lowerNative(module)
verifyIr(plan.module)
for target in [Amd64Target, Arm64Target]:
  doAssert emitNative(plan.module, target).bytes.len > 0

for backend in [InterpretScript, AutoScript]:
  var calls: seq[int64]
  var host = initHost(allowImports = true)
  host.addQuery("readValue", 1, proc(args: openArray[int64]): int64 =
    calls.add(10)
    4)
  host.addFunction("choose", 0, proc(args: openArray[int64]): int64 =
    calls.add(1)
    7)
  host.addFunction("operand", 0, proc(args: openArray[int64]): int64 =
    calls.add(20)
    3)
  host.addFunction("writeValue", 2, proc(args: openArray[int64]): int64 =
    calls.add(args)
    0)
  let source = """
import host
object Handle =
  token: int
func getValue(h: Handle): float64 =
  return float64(readValue(h.token))
proc setValue(h: Handle, value: float64) =
  discard writeValue(h.token, value.toInt)
thread main() =
  Handle(choose()).value += float64(operand())
"""
  discard initRuntime(compile(source, host, backend = backend)).run()
  doAssert calls == @[1'i64, 10, 20, 7, 7], $calls

echo "Compound assignment checks passed"
