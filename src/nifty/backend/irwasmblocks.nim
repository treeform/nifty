## Exact block matching shared by WASM64 vector loop selectors.
import irs

proc matches*(fn: IrFunction, data: IrBlock, parameters: int,
    term: IrTerminatorKind, ops: openArray[IrOpcode]): bool {.raises: [].} =
  ## Account for every instruction, including any additional side effects.
  ## A branch must test the result of the final comparison.
  if data.parameters.count != parameters or data.terminator.kind != term or
      data.instructions.count != ops.len:
    return false
  for i, op in ops:
    let item = fn.instructions[data.instructions.first + i]
    if item.op != op or item.volatile:
      return false
  if term == BranchTerminator:
    if ops.len == 0 or ops[^1] != CompareOp:
      return false
    let test = fn.instructions[data.instructions.first + ops.high]
    return int32(fn.operands[data.terminator.arguments.first]) == test.results.first
  true
