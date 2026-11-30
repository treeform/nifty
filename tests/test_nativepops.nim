import std/[os, strutils]
import ../src/nifty/[loader, parser, checker, lowering]
import ../src/nifty/backend/[irchecks, irs]

const SourcePath = "tests/native/pop_inline.nifty"
let source = parse(loadTokens(readFile(SourcePath), SourcePath,
  SourcePath.parentDir))
check(source)
let plan = lowerNative(source, SourcePath)
verifyIr(plan.module)
for host in plan.hosts:
  doAssert host.operation != "pop"
var found = false
for function in plan.module.functions:
  if function.name.endsWith("discardFrame"):
    found = true
    for item in function.instructions:
      doAssert item.op != HostCallOp
      doAssert item.op != MoveBytesOp
doAssert found
echo "Nonowning sequence pops lower without runtime calls"
