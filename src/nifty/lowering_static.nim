## Starting values and constant tables as bytes. Included by lowering.nim.

proc writeStatic(g: var Lower, e: Expr, t: Typ, id, base: int) =
  ## Stores one checked literal tree in the zeroed initial data.
  template at(offset: int): pointer = addr g.plan.initialData[base + offset]
  if e.kind == NoneExpr: return
  if e.wrapOpt:
    g.plan.initialData[base + g.plan.layouts[id].okOffset] = 1
    e.wrapOpt = false
    g.writeStatic(e, deOpt(t), g.layout(deOpt(t)), base)
    e.wrapOpt = true
    return
  let layout = g.plan.layouts[id]
  case e.kind
  of IntExpr: writeInteger(at(0), layout, e.ival)
  of FloatExpr:
    let number = canonicalFloat(e.fval)
    if layout.bytes == 4: cast[ptr float32](at(0))[] = float32(number)
    else: cast[ptr float64](at(0))[] = number
  of BoolExpr: cast[ptr uint8](at(0))[] = uint8(e.bval)
  of StrExpr:
    cast[ptr int64](at(0))[] = int64(e.sval.len)
    if e.sval.len > 0:
      copyMem(at(layout.dataOffset), unsafeAddr e.sval[0], e.sval.len)
  of ArrayExpr:
    let stride = int(g.plan.layouts[layout.elem].bytes)
    for i, kid in e.kids:
      g.writeStatic(kid, t.elem, layout.elem, base + i * stride)
  of ObjectExpr:
    if e.kids.len < layout.fields.len:
      initializeValue(g.plan.layouts, id, at(0))
    for i, kid in e.kids:
      let index = e.constructorField(i)
      g.writeStatic(kid, t.fields[index].typ, layout.fields[index].typ,
        base + layout.fields[index].offset)
  of UnionWrapExpr:
    let member = e.kids[0].typ
    cast[ptr int64](at(0))[] = member.typeId
    g.writeStatic(e.kids[0], member, g.layout(member), base + layout.dataOffset)
  else:
    raise newException(NiftyError,
      "Internal compiler error: value is not constant: " & $e.kind)
