## Named fields retain source-order proofs and cannot bypass constructor rules.
import std/strutils
import ../src/nifty

proc rejects(source, message: string) =
  try:
    discard compileToC(source, "named.nifty")
    raise newException(AssertionDefect, "accepted invalid constructor: " & message)
  except NiftyError as e:
    doAssert message in e.msg, e.msg

const Point = "object Point =\n  x: 0 .. 10\n  y: 0 .. 10\n"
for item in [
    ("Point(z: 1)", "unknown constructor field 'z'"),
    ("Point(x: 1, x: 2)", "duplicate constructor field 'x'"),
    ("Point(x: 1, 2)", "cannot mix named and positional"),
    ("Point(1, y: 2)", "cannot mix named and positional"),
    ("Point(y: 11)", "cannot prove constructor value fits field 'y'"),
    ("Point(y: true)", "field 'y' expects"),
    ("Point(y: none)", "none needs an optional destination"),
    ("Point(1)", "object constructor needs one value per field")]:
  rejects(Point & "thread main() =\n  let p = " & item[0] & "\n  echo p.x\n", item[1])

rejects("func id(x: int): int =\n  return x\nthread main() =\n  echo id(x: 1)\n",
  "named values are only supported in object constructors")
rejects("thread main() =\n  echo float64(x: 1)\n",
  "named values are only supported in object constructors")
rejects("""
object Bag =
  first: string
  second: string
thread main() =
  var text: string
  discard text.add("hello")
  let bag = Bag(second: text, first: text)
  echo bag.first
""", "transferred")

# A later read cannot reuse bounds invalidated by an earlier written field.
rejects("""
object Snapshot =
  later: int
  earlier: int
proc clear(values: var seq[int]): int =
  values.clear()
  return 0
thread main() =
  var values: seq[int]
  discard values.add(7)
  if values.len > 0:
    let item = Snapshot(earlier: clear(values), later: values[0])
    echo item.later
""", "index")

echo "Named constructor rejection checks passed"
