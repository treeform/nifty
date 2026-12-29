## Ensure the SIMD experiment's renderer has no hidden float64 intermediates.
import std/[os, strutils]
import nifty
import nifty/lowering
import nifty/backend/irs

let path = "benchmarks/raytracer_float32.nifty"
let source = readFile(path)
let checked = checkedModule(source, path, path.parentDir)
let plan = lowerNative(checked, path)
const Core = ["vector", "add", "subtract", "scale", "multiply", "dot", "cross",
  "magnitude", "normalize", "newCamera", "center", "lightPosition", "lightColor",
  "getNormal", "objectIntersect", "getProperties", "intersections", "naturalColor",
  "traceRay", "getPoint", "channel", "render"]
var count, singleValues, mathHosts: int
for f in plan.module.functions:
  if f.name notin Core: continue
  inc count
  for value in f.values:
    doAssert value.valueType != Float64Type, f.name & " contains a float64 value"
    if value.valueType == Float32Type: inc singleValues
for host in plan.module.hosts:
  if host.name in ["sqrtf", "floorf", "powf", "roundf"]:
    inc mathHosts
    doAssert host.signature.returns == @[Float32Type]
    for kind in host.signature.parameters: doAssert kind == Float32Type
doAssert count == Core.len and singleValues > 100 and mathHosts >= 4
doAssert "float64" notin source
echo "All ", count, " renderer functions and single-precision math signatures passed"
