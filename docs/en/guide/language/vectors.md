## Vectors and matrices

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#vectors) · [All chapters](../../doc.md)

Built-in `vec2 vec3 vec4`, `mat2 mat3 mat4` and `quat` use `f32` components and have value semantics. Matrices are column-major like GLSL and GLM, so you can pass them directly to shaders. Integer vectors `ivec2 ivec3 ivec4` store `i32` components for grid cells, windows or pixels. Division by zero panics and overflow wraps. Store half-precision values in vertices and textures with `f16(x)` and compute in `f32`. Use `simd` to work with explicit lanes. The C compiler may also vectorize ordinary numeric loops.

```k run
import "std:fmt"
import "std:math"

fun main() {
    pos: vec2 = {1, 2}
    vel := vec2{3, 0.5}
    pos += vel * 2                      // scale the velocity, then add component by component
    fmt.println("{pos} {pos.yx} {math.length(vel):.3}")
    c: vec4 = {1, 0.5, 0.25, 1}         // colors use the aliases r, g, b and a
    fmt.println("{c.rgb} {c.a}")
    m := math.translate(vec3{1, 2, 3})
    p := m * vec4{0, 0, 0, 1}
    fmt.println("{p}")
    q := math.axis_angle({0, 0, 1}, math.radians(f32(90)))
    v := q * vec3{1, 0, 0}              // rotate a vector by q
    fmt.println("{v.x:.2} {v.y:.2}")
}
```

The compiler rejects `v + 1.0`, `vec2 + vec3` and `mat3 * vec4`. Adding two `f16` values gives a `f32`. Convert back explicitly with `f16(...)`. The camera in `std:math` uses a right-handed coordinate system, depth in `0..1` as in Vulkan, Metal and D3D, and angles in radians.

```k run
import "std:fmt"

fun main() {
    cell: ivec2 = {3, 4}
    size := ivec2{1920, 1080}
    fmt.println("{size / 2} {cell + ivec2{1, 0}} {cell.yx}")
    r: mat2 = {{0, 1}, {-1, 0}}
    fmt.println("{r * vec2{1, 0}}")
    h := f16(0.5)
    fmt.println("{h} {f32(h) * 3}")
}
```

### Explicit SIMD

A `simd f32[4]` applies one operation to four independent lanes. Other types include `simd i32[4]`, `simd u32[4]`, `simd f64[2]` and `simd u64[2]`. Use ordinary operators and functions from `std:math` without a separate SIMD import or loop syntax.

```k run
import "std:math"
import "std:fmt"

fun main() {
    packets: list[simd f32[4]] = {{1, 4, 9, 16}, {25, 36, 49, 64}}
    for v in *packets {
        v = math.clamp(math.sqrt(v) * 2.0, 0.0, 10.0)
    }
    fmt.println("{packets[0][3]} {packets[1][3]}")
}
```

A scalar in a SIMD context fills every lane. Comparisons return a mask. Reduce it to a boolean with `math.all(mask)` or `math.any(mask)`. Use `math.select(a, b, mask)` to choose a lane from `a` if its mask is nonzero or from `b` otherwise. Use `math.shuffle` to permute lanes by index.

To load or store lanes in an ordinary array, use a slice of exactly the required length. Bounds are checked. The address need not be 16-byte aligned.

```k run
import "std:fmt"

fun main() {
    samples: f32[6] = {10, 1, 2, 3, 4, 20}
    values: simd f32[4] = samples[1..5]
    samples[1..5] = values * 3.0
    fmt.println("{samples[1]} {samples[4]}")
}
```

The runtime uses SSE2, NEON or WebAssembly SIMD when supported and a portable fallback elsewhere. Integer division and some checks may work lane by lane. SIMD is currently unavailable in compile-time evaluation.
