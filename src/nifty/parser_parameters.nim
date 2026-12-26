## Routine and generic object parameters.

proc sizeParameters(p: Parser, params: seq[string], fields: seq[Token]): seq[bool] =
  ## Tells which $names of a generic object stand for sizes, not types.
  const Arithmetic = ["..", "..<", "+", "-", "*", "/"]
  proc op(at: int): string =
    if at in 0 .. fields.high and fields[at].kind == OpToken: fields[at].text else: ""
  result = newSeq[bool](params.len)
  var open: seq[tuple[name: string, argument: int]]
  for i, token in fields:
    if token.kind != OpToken: continue
    case token.text
    of "[", "(":
      open.add ((if i > 0: fields[i - 1].text else: ""), 0)
    of "]", ")":
      if open.len > 0: discard open.pop
    of ",":
      if open.len > 0: inc open[^1].argument
    of "$":
      let param = if i < fields.high: params.find(fields[i + 1].text) else: -1
      if param < 0: continue
      let (before, after) = (op(i - 1), op(i + 2))
      if before in Arithmetic or after in Arithmetic:
        result[param] = true
      elif open.len > 0 and before in ["[", ","] and after in [",", "]"]:
        let (name, argument) = open[^1]
        if name == "string" or (argument == 0 and after == "," and
            name in ["array", "seq", "queue", "channel", "table"]):
          result[param] = true
        elif name in p.genericObjects and
            argument < p.genericObjects[name].paramIsSize.len and
            p.genericObjects[name].paramIsSize[argument]:
          result[param] = true
    else: discard
