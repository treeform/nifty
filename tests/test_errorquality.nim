## One mistake gives one error, and separate mistakes all appear at once.
import std/[strutils, unittest]
import nifty, nifty/[diagnostics, hotreload]

const Program = """
const Limit = 8
const Speed = 3

object Point =
  x: int32
  y: int32

object Ship =
  place: Point
  hull: 0 .. 100
  name: string

enum Side =
  Left
  Right

var ships: array[Limit, Ship]
var count: 0 .. Limit
var score: 0 .. 1000

func gap(a: Point, b: Point): int =
  return a.x - b.x + a.y - b.y

func scaled(amount: 0 .. 100, factor: 0 .. 10): int =
  return amount * factor

func flip(side: Side): Side =
  if side == Left:
    return Right
  return Left

func average(total: 0 .. 1000, parts: 0 .. 8): int =
  if parts == 0:
    return 0
  return total / parts

proc launch(name: string) =
  if count < Limit:
    let slot = count
    ships[slot].hull = 100
    discard ships[slot].name.copyFrom(name)
    count += 1

proc damage(index: int, amount: 0 .. 100) =
  if index < 0 or index >= Limit:
    return
  let left = ships[index].hull
  if amount > left:
    ships[index].hull = 0
  else:
    ships[index].hull = left - amount

proc advance() =
  for i in 0 ..< count:
    let before = ships[i].place
    ships[i].place.x = wrap(before.x + Speed, 1000)
    echo "moved ", gap(ships[i].place, before)

proc report() =
  var total: 0 .. 800
  for i in 0 ..< Limit:
    let hull = ships[i].hull
    if total <= 700:
      total += hull
  score = total
  echo "average ", average(score, count)
  echo "scaled ", scaled(50, 2), " ", scaled(20, 4)

thread main() =
  launch("Orca")
  launch("Finch")
  advance()
  damage(0, 30)
  damage(1, 40)
  report()
  echo score
  if flip(Left) == Right:
    echo "right"
"""

type Mistake = tuple[before, after, error: string]

const Mistakes: seq[Mistake] = @[
  # Declarations that everything else rests on.
  ("  hull: 0 .. 100", "  hulk: 0 .. 100",
    "type Ship has no field 'hull'; did you mean 'hulk'?\n  also at"),
  ("  hull: 0 .. 100", "  hull: Percent", "unknown type: 'Percent'"),
  ("const Limit = 8", "const Limit = Fleet * 2", "unknown const: 'Fleet'"),
  ("const Limit = 8", "const Limit 8", "expected '='"),
  ("const Limit = 8", "const Most = 8", "unknown const: 'Limit'"),
  ("object Point =", "object Point", "expected '='"),
  ("var ships: array[Limit, Ship]", "var ships: arry[Limit, Ship]",
    "unknown type: 'arry'"),
  ("func gap(a: Point, b: Point): int", "func gap(a: Point, b: Point) int",
    "expected '='"),
  ("enum Side =\n", "enum Side\n", ""),
  ("  Left\n", "  Left Rear\n", ""),
  # A signature that no longer fits its callers.
  ("func average(total: 0 .. 1000, parts: 0 .. 8): int =",
    "func average(total: 0 .. 1000, parts: 0 .. 8, bias: int): int =\n  discard bias",
    "'average' expects 3 argument(s), got 2"),
  ("proc damage(index: int, amount: 0 .. 100) =",
    "proc damage(index: int, amount: 0 .. 100, why: int) =\n  discard why",
    "'damage' expects 3 argument(s), got 2\n  also at"),
  # Mistakes inside a routine.
  ("  if index < 0 or index >= Limit:", "  if indx < 0 or index >= Limit:",
    "unknown identifier: 'indx'; did you mean 'index'?"),
  ("  if index < 0 or index >= Limit:\n    return\n", "",
    "cannot prove index is inside 0 ..< 8"),
  ("  if parts == 0:\n    return 0\n", "", "cannot prove 'parts' is not zero"),
  ("    let slot = count", "    let slot = cuont",
    "unknown identifier: 'cuont'; did you mean 'count'?"),
  ("    let slot = count", "    let slot count", ""),
  ("    let before = ships[i].place", "    let before = ships[i].place)", ""),
  ("    let before = ships[i].place", "    let before = (ships[i].place", "expected ')'"),
  ("  for i in 0 ..< count:", "  for i in 0 ..< cout:", "unknown identifier: 'cout'"),
  ("  for i in 0 ..< count:", "  for i on 0 ..< count:", ""),
  ("  var total: 0 .. 800", "  var total: Score", "unknown type: 'Score'"),
  ("  var total: 0 .. 800", "  var totals: 0 .. 800", "unknown identifier: 'total'"),
  ("    if total <= 700:", "    if total <= 700", "expected ':'"),
  ("  launch(\"Orca\")", "  lunch(\"Orca\")",
    "unknown func or proc: 'lunch'; did you mean 'launch'?"),
  ("  if flip(Left) == Right:", "  if flip(Left) == 3:", ""),
  ("  score = total", "  score = totl", "unknown identifier: 'totl'"),
]

proc failure(source: string): ref NiftyError =
  try: discard checkedModule(source, "game.nifty")
  except NiftyError as error: return error
  doAssert false, "expected a compile error"

proc broken(mistakes: openArray[Mistake]): string =
  result = Program
  for mistake in mistakes:
    doAssert result.count(mistake.before) == 1, mistake.before
    result = result.replace(mistake.before, mistake.after)

suite "one cause, one error":
  test "the program itself is valid":
    discard checkedModule(Program, "game.nifty")

  test "a single mistake is never repeated or followed by others":
    for mistake in Mistakes:
      checkpoint mistake.after
      let error = failure(broken([mistake]))
      checkpoint error.msg
      check error.diagnostics.len == 1
      check mistake.error in error.msg

  test "separate mistakes appear in one compilation":
    let error = failure(broken([
      ("  y: int32", "  y: in32", ""),
      ("  return amount * factor", "  return amount * factr", ""),
      ("    return Right\n", "    return Rigt\n", ""),
      ("  return total / parts", "  return total / (parts - 1)", ""),
      ("ships[slot].name.copyFrom(name)", "ships[slot].title.copyFrom(name)", ""),
      ("    ships[index].hull = left - amount",
        "    ships[index].hull = left - amount + bonus", ""),
      ("    echo \"moved \", gap(ships[i].place, before)",
        "    echo \"moved \", gap(ships[i].place, before", ""),
      ("  echo \"average \", average(score, count)",
        "  echo \"average \", averag(score, count), extra", ""),
      ("  damage(0, 30)", "  damage(0, 30, 1)", ""),
      ("    echo \"right\"\n", "    let spare = 1\n    echo \"right\"\n", ""),
    ]))
    checkpoint error.msg
    for expected in ["unknown type: 'in32'", "'factr'; did you mean 'factor'?",
        "'Rigt'; did you mean 'Right'?", "cannot prove the divisor is not zero",
        "no field 'title'", "unknown identifier: 'bonus'", "expected ')'",
        "'averag'; did you mean 'average'?", "unknown identifier: 'extra'",
        "'damage' expects 2 argument(s), got 3", "'spare' is never used"]:
      check expected in error.msg
    check error.diagnostics.len == 11

suite "how errors are shown":
  test "one error lists the first places":
    var source = ""
    for i in 1 .. 200: source.add "proc p" & $i & "() =\n  missing()\n"
    let error = failure(source & "thread main() =\n  p1()\n")
    check error.diagnostics.len == 1
    check error.diagnostics[0].also.len == MaxPlaces
    check error.diagnostics[0].more == 200 - 1 - MaxPlaces
    check "\n  also at 4:3, 6:3," in error.msg
    check error.msg.endsWith("42:3 and 179 more places")
    check error.describe.endsWith("\n1 error in 200 places")

  test "real errors come before style errors and are shown first":
    var source = ""
    for i in 1 .. 15:
      source.add "proc p" & $i & "() =\n  let spare" & $i & " = 1\n  missing" & $i & "()\n"
    let error = failure(source & "thread main() =\n  p1()\n")
    checkpoint error.msg
    check error.diagnostics.len == MaxErrors
    check error.hidden == 10
    for i, item in error.diagnostics: check item.style == (i >= 15)
    check error.describe.endsWith("20 of 30 errors shown; fix these first")

  test "a place in another file names it":
    let error = failure("import json\nthread main() =\n  echo json.nothing, json.nothing\n")
    check error.diagnostics.len == 1
    check error.diagnostics[0].also == @[SourcePlace(file: "game.nifty", line: 3, column: 27)]

  test "scripts and live edits report the same errors":
    let source = "thread main() =\n  let spare = 1\n  echo nope, nada\n"
    let store = newMemoryFileStore()
    store.setFile("main.nifty", "thread main() =\n  echo 1\n")
    let hot = initHotProgram("main.nifty", store.provider())
    store.setFile("main.nifty", source)
    try:
      discard hot.checkForChanges()
      check false
    except NiftyError as error: check error.diagnostics.len == 3
    try:
      discard compile(source)
      check false
    except ScriptError as error: check error.diagnostics.len == 3
