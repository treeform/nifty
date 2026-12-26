## Finds the routines a call may be given as compile-time arguments.

proc routineCandidates(c: Ctx, e: Expr): seq[string] =
  ## The routines a plain name may stand for; empty when it is not a routine.
  if e.kind != IdentExpr or e.sval notin c.allRoutines: @[]
  elif e.directCall: @[e.sval]
  else: c.overloads.getOrDefault(e.sval, @[e.sval])

proc declaration(c: Ctx, name: string): Routine =
  ## A routine or an unbound generic, whichever has this unique name.
  if name in c.routineTab: c.routineTab[name]
  else: c.generics.getOrDefault(name)

proc takesRoutines(c: Ctx, name: string): bool =
  for callee in c.overloads.getOrDefault(name, @[name]):
    if callee in c.generics:
      for parameter in c.generics[callee].params:
        if parameter.signature != nil: return true

proc collectPassedWrites(c: Ctx, e: Expr, names: var HashSet[string]) =
  ## A generic may run the routines it was given, so their writes count too.
  for argument in e.kids:
    for name in c.routineCandidates(argument):
      for global in c.routineWrites.getOrDefault(name): names.incl global
