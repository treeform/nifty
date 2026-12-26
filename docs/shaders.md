# Custom shaders in Nifty

Put a `shader` block in a game module. The normal Nifty build compiles its
graphics or compute stages to GLSL and compiles the gameplay for the selected
CPU backend. A renderer supplies textures and uniforms and compiles and links
the GLSL on its graphics device.

```nim
shader paint:
  proc vertex(position: Vec3, uv: Vec2, mvp: Uniform[Mat4], texCoord: var Vec2) =
    gl_Position = mvp * vec4(position, 1.0)
    texCoord = uv

  proc fragment(color: var Vec4, texCoord: Vec2, albedo: Uniform[Sampler2D],
                tint: Uniform[Vec3]) =
    var rgb = texture(albedo, texCoord).rgb
    when defined(TINT):
      rgb *= tint
    color = vec4(rgb, 1.0)

thread main() =
  echo paint.vertex
  echo paint.fragment
```

## Run the example

From the Nifty checkout, build the compiler and try the
[ripple shader](../examples/shader.nifty). This standalone program prints both
stages. The [Nim host](../examples/shader_host.nim) compiles the same file,
registers its stages by ID and checks that gameplay binds the material once
across two ticks. It requires no graphics context.

```sh
nim r tools/build.nim
./nifty run examples/shader.nifty -d:FOAM
nim r examples/shader_host.nim
nim r tests/test_glsl.nim
```

On Windows use `.\nifty.exe`. The tests run additional GLSL compilation and
link checks when `glslangValidator` is on PATH.

## Renderer integration

* Compile the game normally with `nifty/scripting`. Pass feature names to
  `initHost(defines = @["embedded", "FOAM"])`. Use `backend = AutoScript` or
  request the native architecture explicitly.
* At load time, group `program.shaders` by `id`. Each `ShaderSource` contains
  `file`, `name`, `stage` (`shaderVertex`, `shaderFragment` or `shaderCompute`),
  `id` and GLSL `source`. Link each pair or compute program and map its ID to the
  resulting material. A block may also supply just one stage for pairing with
  an engine stage.
* Each stage's `uniforms` lists its declared `Uniform[T]` parameters in
  source order, including unused ones. Import `nifty/glsltypes` for
  `ShaderUniform` and `GType`. Each record contains the name, element kind,
  array length (zero for a single value) and image binding (-1 otherwise).
  Merge matching names across stages before generating typed host setters.
  Resolve device locations again after linking, since drivers may reorder
  or remove fields. Storage buffers have separate bindings.
* During gameplay, use `paint.id` with a host function such as
  `bindMaterial(paint.id)`. The ID is a positive 31-bit integer literal.
  This path works with scalar native callbacks and has no per-frame shader
  string construction, parsing or name lookup.
* Stage properties such as `paint.vertex`, `paint.fragment` and
  `waves.compute` expand to string literals. Referencing
  them embeds the source in standalone builds. String-valued host callbacks
  currently require interpreted scripting. A standalone executable using
  only `.id` needs a host-side material registry.
* A game can import another Nifty module and use `materials.paint.id`.
  Shader helpers live inside the block. Pass gameplay data through uniforms.
  The usual script import restrictions still apply.
* After a successful hot reload, compare stages by ID and source, then
  relink changed materials. IDs depend on the module path and block name
  and survive edits and reordering. Treat them as program-local. The loader
  rejects ID collisions. Shader edits reload module declarations and reuse
  cached native functions. Failed Nifty compilation preserves the previous
  program. Keep the previous GPU material until its replacement links.
* For offline tooling, import `nifty` and call
  `compileShaders(source, filename, directory, defines = @["TINT"])`.
  This resolves imports and compiles shader blocks without checking CPU code.
  Use the scripting API with a restricted host for untrusted scripts.

## Shader language

Numeric updates use `+=`, `-=`, `*=`, `/=`, and integer `%=`. These also
work on shader vectors and matrices wherever the corresponding arithmetic
operation is valid. Clear self-updates such as `x = x + value` are rejected
with a diagnostic requesting `x += value`, just as in CPU code.

Stage parameters follow Shady's convention. Plain values are inputs,
`var` values are outputs, and `Uniform[T]` is read-only. `Attribute[T]`
explicitly marks a vertex input. Vertex attributes and fragment outputs
get consecutive locations in declaration order. Matrix attributes consume
one location per column. Varyings match by name and type, with flat
interpolation for integers. A shared uniform must have the same type in
both stages. Built-ins such as `gl_Position`, `gl_VertexID`,
`gl_FragCoord`, `gl_FrontFacing` and `gl_FragDepth` have stage-specific
types and access rules. They can also appear explicitly in the signature.

| Feature | Supported subset |
| --- | --- |
| Scalars | `float32`, signed 32-bit `int` and `int32`, `uint32`, `bool` |
| vmath syntax | `Vec2` through `Vec4`, `IVec`, `UVec`, `BVec` families, `Mat2` through `Mat4`, lowercase constructors and vector arithmetic |
| Components | `v.x`, `v.xy`, `v.bgr`, `v.st`, constant indices, writable swizzles with distinct lanes |
| Constructors | `vec3()` gives zero, `vec3(x)` splats, `vec3(xy)` extends with zero, `vec4(rgb, 1.0)` appends alpha, `mat4()` gives the identity |
| Math | `v.normalize`, `v.length`, `a.dot(b)`, `dist`, `cross`, `reflect`, `mix`, `smoothstep`, trig, powers, matrix inverse and transpose |
| Textures | `Sampler2D`, `SamplerCube`, `Sampler2DShadow`, `Sampler3D`, `Sampler2DArray`, `Sampler2DMS`, `texture`, `textureLod`, `textureSize`, 2D and multisample `texelFetch` |
| Control | Int, float and bool constants, typed value-returning `func` helpers, `let`, `var`, assignment, `if/elif/else`, conditional expressions, constant range loops, `break`, `continue`, `return` |
| Fragment only | `dFdx`, `dFdy`, `fwidth`, `discardFragment()` |

Shader blocks use the Nifty parser with separate GPU type checks. Arithmetic
follows GLSL rules. The CPU range and overflow proofs do not apply. The
compiler diagnoses unsupported operations, recursive calls, bad swizzles,
read-only writes, never-written outputs and mismatched stage interfaces.
Ensure every live path initializes its outputs. This subset excludes host
calls, allocation, CPU globals, user objects, unbounded loops and geometry
stages. The host controls whether to submit a shader to the GPU. Treat GPU
programs as trusted input. CPU execution budgets do not limit GPU work.

## Sharing shader code

Declare `shaderlib fullscreen:` at module scope and put a vertex entry point
or helper routines inside it. Use `include fullscreen` at the top of each
shader that needs them. Includes resolve earlier declarations in the same
module without reading files. Helpers see the stage inputs and uniforms.
Use a `proc` with `var` parameters for in-place updates. Each such argument
must be writable and lowers to GLSL `inout`.

## Compute programs

Use a separate shader block for each compute dispatch. The host binds
buffers and images, dispatches workgroups and orders accesses across passes.

```nim
shader copyTile:
  const workgroupX = 16
  const bindingData = 1
  const bindingDest = 2
  var tile: array[16, Vec4]
  proc compute(data: ReadBuffer[Vec4], dest: Uniform[ImageRGBA16FArray]) =
    let i = int(gl_LocalInvocationID.x)
    tile[i] = data[int(gl_GlobalInvocationID.x)]
    barrier()
    imageStore(dest, ivec3(gl_GlobalInvocationID), tile[i])
```

`workgroupX`, `workgroupY` and `workgroupZ` default to one. Top-level
fixed arrays are shared within the workgroup. Each storage parameter needs
a `binding` constant followed by its capitalized name. `ReadBuffer[T]`,
`WriteBuffer[T]` and `StorageBuffer[T]` use std430 layout. `Mat2x4` holds
two columns of four floats. Use `Uniform[ImageR16FArray]` or
`Uniform[ImageRGBA16FArray]` for write-only image arrays. Bind nonempty
buffers, size the dispatch for the destination and ensure every invocation
in a workgroup reaches each barrier together.

## Defines and targets

Use `-d:FOAM` in the normal CLI build, or supply `"FOAM"` in the host's
`defines`. Feature flags select `when defined(FOAM)` in both CPU and shader
code. Uppercase flags also produce `#define FOAM 1` in GLSL. Other feature
names receive the `NIFTY_DEFINE_` prefix in GLSL. Use integer `const`
declarations inside the block for numeric settings.

| Target switch | Output | Symbol inside the shader |
| --- | --- | --- |
| Graphics default or `-d:glsl410` | Desktop GLSL 4.10 core | `glsl410` |
| Compute default or `-d:glsl430` | Desktop GLSL 4.30 core | `glsl430` |
| `-d:glsl330` | Desktop GLSL 3.30 core | `glsl330` |
| `-d:glslES` | GLSL ES 3.00 | `glslES` |

Shader blocks additionally see `shader`, `glsl`, and the active stage
(`vertex`, `fragment` or `compute`). Automatic CPU operating-system symbols
stay out of the shader. The emitted source defines `NIFTY_GLSL` and one of
`NIFTY_VERTEX`, `NIFTY_FRAGMENT` or `NIFTY_COMPUTE`.
