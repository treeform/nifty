## Compare the optimized write filter with the full path/alias search.
include ../src/nifty/checker

proc dropFactsReference(c: var Ctx, writes: openArray[Place],
    keep: openArray[string] = [], prefix = "") =
  var stale: seq[string]
  for key in c.facts.keys:
    if key in keep or (prefix != "" and key.startsWith(prefix)): continue
    block search:
      for item in factPlaces(key):
        for written in writes:
          if c.mayReach(written, item.place):
            stale.add key
            break search
  for key in stale: c.facts.del key

const FactKeys = ["", "unit", "units", "unit.hp", "units.hp", "unit.hp.now",
  "unit.hit", "unit0.hp", "unit01.hp", "alias.hp", "both.hp", "item.hp",
  "array.[0].hp", "array.[1].hp", "array.[?].hp", "array.[@index].hp",
  "array.[@other].hp", "index", "other", "array.len", "*.hp", "*",
  "[0].hp", "[?].hp", "unit@ok", "unit@borrow@named", "named", "limit",
  "unit@lt|limit", "array.[@index]@lt|limit", "@ok", "unit.[@unclosed"]

let writeCases: seq[seq[Place]] = @[
  @[], @[newSeq[string]()], @[@["*"]], @[@["missing"]], @[@["unit"]],
  @[@["unit", "hp"]], @[@["unit", "hp", "now"]], @[@["unit", "*"]],
  @[@["unit0"]], @[@["units"]], @[@["alias", "hp"]], @[@["both", "hp"]],
  @[@["item", "hp"]], @[@["array", "[0]", "hp"]],
  @[@["array", "[1]", "hp"]], @[@["array", "[?]", "hp"]],
  @[@["array", "[@index]", "hp"]], @[@["array", "*"]], @[@["array", "len"]],
  @[@["index"]], @[@["other"]], @[@["named"]], @[@["limit"]],
  @[@["[?]", "hp"]], @[@["[0]", "hp"]], @[@["unit", "hp"], @["other"]]]

var comparisons = 0
for aliasMode in 0 .. 2:
  for writes in writeCases:
    for retained in 0 .. 2:
      var actual: Ctx
      for key in FactKeys: actual.facts[key] = Fact(lo: 1, hi: 9, notZero: true)
      if aliasMode > 0: actual.cur = Routine()
      if aliasMode == 2:
        actual.cur.aliases["alias"] = @[@["unit"]]
        actual.cur.aliases["both"] = @[@["unit"], @["units"]]
        actual.cur.aliases["item"] = @[@["array", "[?]"]]
        actual.cur.aliases["index"] = @[@["array", "[0]"]]
      var expected = actual
      let keep = if retained == 1: @["unit.hp", "index"] else: @[]
      let prefix = if retained == 2: "unit@" else: ""
      actual.dropFacts(writes, keep, prefix)
      expected.dropFactsReference(writes, keep, prefix)
      doAssert actual.facts == expected.facts,
        "Fact invalidation differs for writes " & $writes & ", alias mode " & $aliasMode
      inc comparisons

echo comparisons, " fact-invalidation cases match the full path/alias search"

block joiningDeclaredRanges:
  var c: Ctx
  c.globals["number"] = Typ(kind: IntType, rlo: 0, rhi: 100)
  c.facts["number"] = Fact(lo: 7, hi: 7, notZero: true)
  let
    two = {"number": Fact(lo: 2, hi: 2, notZero: true)}.toTable
    five = {"number": Fact(lo: 5, hi: 5, notZero: true)}.toTable
  var absent: Table[string, Fact]
  doAssert c.joinFacts(@[]).len == 0
  doAssert c.joinFacts(@[two]) == two
  doAssert c.joinFacts(@[two, five])["number"] ==
    Fact(lo: 2, hi: 5, notZero: true)
  # A missing path needs the declaration, not the current point's fact.
  for paths in [@[two, absent, absent], @[absent, two, absent]]:
    doAssert c.joinFacts(paths)["number"] == Fact(lo: 0, hi: 100)
  # A later merge can have different declarations or lexical scopes.
  c.globals["number"] = Typ(kind: IntType, rlo: 1, rhi: 9)
  doAssert c.joinFacts(@[two, absent, absent])["number"] ==
    Fact(lo: 1, hi: 9, notZero: true)
  c.scopes.add {"number": Sym(kind: LocalSym,
    typ: Typ(kind: IntType, rlo: -4, rhi: 4))}.toTable
  doAssert c.joinFacts(@[two, absent])["number"] == Fact(lo: -4, hi: 4)
  let predicate = {"number@ok": Fact(lo: 1, hi: 1, notZero: true)}.toTable
  doAssert c.joinFacts(@[predicate, predicate]) == predicate
  doAssert c.joinFacts(@[predicate, absent]).len == 0

echo "Fact joins preserve missing paths, declarations, scopes and predicates"
