# Rattle GPU target

This experimental target is a Rattle library and a standalone compiler for
a small, homogeneous numeric subset of Rattle. It parses one entry function
per source and emits a Vulkan 1.0 SPIR-V module directly. No external shader
compiler or shader source language is used. The SPIR-V math instructions
use the standard GLSL.std.450 instruction set. This target has its own
bounded parser. It does not run the CPU frontend, borrow checker or proofs.

## Entries

| Function | Parameter order | Result |
| --- | --- | --- |
| vertex | Four f32 clip coordinates x, y, z, w | Vec4 position |
| fragment | Four f32 material channels r, g, b, a and optionally two f32 pixel coordinates x, y | Vec4 color |
| compute | Index and input value, both u32 or both f32 | Scalar of the same type |

Parameter names are free. For example, [compute.rt](compute.rt) transforms
integer elements, [float.rt](float.rt) maps floats, [vertex.rt](vertex.rt)
passes through positions and [fragment.rt](fragment.rt) shades pixels.

Each body takes zero or more immutable let bindings and one explicit return.
Scalar type annotations on bindings are optional. Use parentheses, decimal
numbers, line comments and the operators +, - and *. Unsigned integers
support &, ^ and | with wrapping arithmetic. Float expressions support
unary minus, division, abs, floor, fract, sin, cos, sqrt, min and max.
Vec4 results use vec4 with four scalar arguments. No branches, loops,
user functions, pointer operations, dynamic allocation or arbitrary resource
bindings are available to GPU programs yet.

## Build and validate

From the compiler repository root, use the existing AnTT toolchain in WSL
and Windows Clang with MinGW. Run in PowerShell with the Windows backend
and spirv directories checked out.

```powershell
New-Item -ItemType Directory -Force out
$src = 'rattle/compiler/backend/spirv'
wsl.exe -d Ubuntu-24.04 --exec bash rattle/compiler/backend/windows/build.sh "$src/io.rt" "$src/compiler.rt" "$src/main.rt"
clang.exe -x c -std=gnu17 -O2 -fwrapv -fno-strict-aliasing -fno-builtin out/windows.i -o out/rattlegpu.exe
Copy-Item "$src/compute.rt" out/shader.rt
Set-Location out
./rattlegpu.exe
if ($LASTEXITCODE -eq 0) { spirv-val --target-env vulkan1.0 shader.spv }
```

The standalone tool uses shader.rt and shader.spv in its working directory.
Exit codes 1 to 5 indicate input open, allocation, compile, output open and
output write failure respectively. Only consume output on success. The host
library needs allocate_bytes and free_bytes. Call compile_gpu with a borrowed
byte pointer and length. A zero word count signals failure. The error field
is the parser byte offset. Release successful code exactly once using
release_gpu. Limit inputs to 64 KiB, 128 names, 48 expression recursion
levels, 4095 declaration words and 12287 function words.

## Shader ABI

The emitted entry is main. Vertex inputs at locations 0, 1 and 2 are
clip position (vec4), color (vec4) and UV plus texture weight (vec3).
Color and UV pass through to fragment locations 0 and 1. Fragment binding 0
in set 0 is a combined image sampler. Compute binding 0 in set 0 is a
storage buffer with four-byte scalar stride. One invocation per workgroup
reads and replaces its own element. The host must dispatch precisely one
workgroup per element along X, with Y and Z equal to one. Floating point
kernels receive the index converted to f32. Use trusted source only.
