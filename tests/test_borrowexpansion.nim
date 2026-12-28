## Immutable indices are shared within a module but parameters stay local.
import std/[sets, unittest]
import ../src/nifty/[borrows, types]

proc indexedBorrow(index: string): Stmt =
  Stmt(kind: LetStmt, name: "item", borrow: Borrow(name: "item"),
    init: Expr(kind: IndexExpr, kids: @[
      Expr(kind: IdentExpr, sval: "items"),
      Expr(kind: IdentExpr, sval: index)]))

suite "Borrow expansion":
  test "constants and value parameters need no saved index":
    let constants = ["offset"].toHashSet
    let immutable = proc(name: string): bool = name in constants
    for index in ["offset", "position"]:
      let routine = Routine(params: @[Param(name: "position")],
        body: @[indexedBorrow(index)])
      routine.expandBorrows(immutable)
      check routine.body.len == 1
      check routine.body[0].kind == BlockStmt
      check routine.body[0].value.kids[1].sval == index
      check routine.body[0].borrow.captures.len == 0

  test "value parameters do not make another routine's indices immutable":
    let constants = ["offset"].toHashSet
    let immutable = proc(name: string): bool = name in constants
    let first = Routine(params: @[Param(name: "position")],
      body: @[indexedBorrow("position")])
    first.expandBorrows(immutable)
    for parameters in [newSeq[Param](), @[Param(name: "position", isVar: true)]]:
      let routine = Routine(params: parameters,
        body: @[indexedBorrow("position")])
      routine.expandBorrows(immutable)
      check routine.body.len == 2
      check routine.body[0].kind == LetStmt
      check routine.body[0].capturedIndex
      check routine.body[0].init.sval == "position"
      check routine.body[1].value.kids[1].sval == routine.body[0].name
      check routine.body[1].borrow.captures == @[(routine.body[0].name, "position")]
    check constants == ["offset"].toHashSet
