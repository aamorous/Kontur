// Desktop-only precomputation. No ray tracing or chart fitting runs on the phone.
package lightbake

import "std:math"
import "std:iter"
import "png"
import "std:binary"
import "std:fmt"
import "model"
import "meshwork"
import "scenery"
import f "lightfield"

pub struct Options {
    pub sun: vec3
    pub size: int
    pub density: f32
    pub sky_samples, sun_samples: int
    pub volume: ViewVolume
    pub lamps: list[Lamp]
    pub shadows: ShadowMesh
}

struct Layout {
    tiles: list[f.Chart]
    height: int
}

fun layout(set: &scenery.Set, size: int, density: f32, volume: &ViewVolume, boxes: &list[Solid]) -> Layout {
    cube := model.primitive_data(model.Primitive.Cube)
    plane := model.primitive_data(model.Primitive.Plane)
    all: list[f.Chart]
    heads := iter.filled(size + 1, -1)
    next: list[int]
    for i, p in &set.pieces {
        if !f.eligible(p) {
            continue
        }
        is_plane := p.form == model.Primitive.Plane
        count := is_plane ? 1 : 6
        for side in 0..count {
            face := is_plane ? f.surface(p, &plane, side) : f.surface(p, &cube, side)
            mid := face.at + (face.across + face.down) * 0.5
            if (mid.y < -0.001 && face.normal.y < -0.999) || hidden(face, i, boxes, volume) {
                continue
            }
            width, height := math.length(face.across), math.length(face.down)
            dist := math.max(math.abs(mid.x), math.abs(mid.z))
            // Spend texels on traversable ground and human-height facades.
            rate := is_plane ? density * 1.275 : density
            if dist > 27 || mid.y > 6.5 {
                rate *= 0.225
            } else if mid.y > 4.8 || (face.normal.y < -0.95 && mid.y < 0.25) {
                rate *= 0.55
            }
            if math.min(width, height) < 0.23 || p.cutoff > 0 {
                rate *= 0.53
            }
            w := math.min(size - 2, math.max(1, int(math.ceil(width * rate)) + 1))
            h := math.min(size - 2, math.max(1, int(math.ceil(height * rate)) + 1))
            if width * height < 0.015 || p.cutoff > 0 && width * height < 0.081 {
                w, h = 1, 1
            }
            next.push(heads[h])
            heads[h] = all.len
            all.push({piece: i, face: side, w: w, h: h})
        }
    }
    // Height buckets give a deterministic shelf layout without per-rectangle sorts.
    result: Layout
    result.tiles.reserve(all.len)
    x, y, row := 0, 0, 0
    for j in 0..size {
        h := size - j
        i := heads[h]
        for i >= 0 {
            c := all[i]
            if x + c.w + 2 > size {
                x, y, row = 0, y + row, 0
            }
            c.x, c.y = x + 1, y + 1
            x += c.w + 2
            row = math.max(row, c.h + 2)
            result.tiles.push(c)
            i = next[i]
        }
    }
    result.height = y + row
    return result
}

// Optional opaque props contribute silhouettes to both the sky and direct
// lighting. Geometry is only retained by the offline baker.
pub struct ShadowMesh {
    pub positions: list[vec3]
    pub indices: list[u32]
}

pub fun caster(m: *ShadowMesh, points: &list[vec3], indices: &list[u32], t: model.Transform) -> void or string {
    if indices.len % 3 != 0 {
        return fail "lightbake: нужны полные треугольники"
    }
    for i in &indices {
        if int(i) >= points.len {
            return fail "lightbake: неверный индекс вершины"
        }
    }
    start := u32(m.positions.len)
    a, b, c := model.rotation_rows(t.rotation)
    for point in &points {
        local := point * t.scale
        m.positions.push(t.position + vec3{math.dot(a, local), math.dot(b, local), math.dot(c, local)})
    }
    for i in &indices {
        m.indices.push(start + i)
    }
    return ok
}

fun geometry(set: &scenery.Set, other: &ShadowMesh = {}) -> meshwork.Acceleration or string {
    kinds: model.Geometry[5]
    for i in 0..5 {
        kinds[i] = model.primitive_data(model.Primitive(i))
    }
    points := other.positions.clone()
    indices := other.indices.clone()
    for p in &set.pieces {
        if !p.shadow || p.tint.w < 0.93 || p.emission > 0.4 || p.form == model.Primitive.Plane {
            continue
        }
        g := &kinds[int(p.form)]
        t := &p.pose
        offset := u32(points.len)
        for v in &g.vertices {
            points.push(t.position + model.turn(v.pos * t.scale, t.rotation))
        }
        for j in &g.indices {
            indices.push(offset + j)
        }
    }
    fmt.println("Casters {indices.len/3} tris")
    return meshwork.acceleration(&points, &indices)
}

fun sample_sky(tree: &meshwork.Acceleration, pos, n, x, y: vec3, directions: &list[vec3]) -> f32 {
    blocked := f32(0)
    for dir in &directions {
        ray := dir.x * x + dir.y * y + dir.z * n
        distance := meshwork.trace(tree, pos, ray, 4.2)
        blocked += 0.76 / (1 + distance * 3.7) + 0.24 * (1 - math.smoothstep(f32(0), f32(4.2), distance))
    }
    return math.clamp(1.044 - 0.882 * blocked / f32(directions.len), f32(0.323), f32(1))
}

fun sample_sun(tree: &meshwork.Acceleration, pos: vec3, solar: &list[vec3]) -> f32 {
    visibility := f32(0)
    for d in &solar {
        if meshwork.trace(tree, pos, d, 47) > 46.99 {
            visibility += 1
        }
    }
    return visibility / f32(solar.len)
}

fun ratio(i, n: int) -> f32 = n <= 1 ? f32(0.5) : f32(i) / f32(n - 1)

// Warm fixtures and cool window fill use the same chart channels as
// hemispherical occlusion. The independent alpha stores solar visibility.
fun incident(tree: &meshwork.Acceleration, at, normal: vec3, sky: f32, lamps: &list[Lamp]) -> vec3 {
    energy := vec3{sky, sky, sky}
    for lamp in &lamps {
        delta := lamp.at - at
        d2 := math.dot(delta, delta)
        facing := math.dot(delta, normal)
        if d2 >= lamp.radius * lamp.radius || d2 < 0.000001 || facing <= 0 {
            continue
        }
        distance := math.sqrt(d2)
        if meshwork.trace(tree, at, delta / distance, distance) < distance - 0.018 {
            continue
        }
        falloff := 1 - d2 / (lamp.radius * lamp.radius)
        energy += lamp.color * (facing / distance * falloff * falloff / (1 + 0.27 * d2))
    }
    return energy
}

fun interp(grid: &list[vec3], w, h: int, s, t: f32) -> vec3 {
    x := s * f32(w - 1)
    y := t * f32(h - 1)
    i, j := int(x), int(y)
    a, b := j * w, math.min(j + 1, h - 1) * w
    k := math.min(i + 1, w - 1)
    u, v := x - f32(i), y - f32(j)
    low := grid[a + i] + (grid[a + k] - grid[a + i]) * u
    high := grid[b + i] + (grid[b + k] - grid[b + i]) * u
    return low + (high - low) * v
}

fun byte(v: f32) -> u8 = u8(255 * math.clamp(v, f32(0), f32(1)) + 0.5)

fun light(tree: &meshwork.Acceleration, chart: &f.Chart, face: &f.Face, tint: vec4, sky, sun: &list[vec3], pixels: *list[u8], edge: int, lamps: &list[Lamp]) {
    x, y := math.normalize(face.across), math.normalize(face.down)
    facing := math.dot(face.normal, sun[0])
    // Irradiance changes much more slowly than the shadow edge. Store a
    // coarser hemispherical estimate and interpolate it at each luxel.
    w := math.min(chart.w, 1 + int(math.ceil(math.length(face.across) * 4.2)))
    h := math.min(chart.h, 1 + int(math.ceil(math.length(face.down) * 4.2)))
    lighting: list[vec3]
    lighting.reserve(w * h)
    offset := face.at + face.normal * 0.016
    for j in 0..h {
        t := math.clamp(ratio(j, h), f32(0.002), f32(0.998))
        for i in 0..w {
            s := math.clamp(ratio(i, w), f32(0.002), f32(0.998))
            point := offset + s * face.across + t * face.down
            ambient := sample_sky(tree, point, face.normal, x, y, sky)
            lighting.push(incident(tree, point, face.normal, ambient, lamps))
        }
    }
    for j in 0..chart.h {
        t := ratio(j, chart.h)
        for i in 0..chart.w {
            s := ratio(i, chart.w)
            pos := offset + s * face.across + t * face.down
            radiance := interp(&lighting, w, h, s, t)
            sunlight := facing <= 0.03 ? f32(0) : sample_sun(tree, pos, sun)
            k := ((chart.y + j) * edge + chart.x + i) * 4
            pixels[k] = byte(tint.x * 0.5 * radiance.x)
            pixels[k + 1] = byte(tint.y * 0.5 * radiance.y)
            pixels[k + 2] = byte(tint.z * 0.5 * radiance.z)
            pixels[k + 3] = byte(sunlight)
        }
    }
    // Duplicate a texel on every edge for bilinear filtering, including corners.
    for j in -1..chart.h + 1 {
        for i in -1..chart.w + 1 {
            if i >= 0 && i < chart.w && j >= 0 && j < chart.h {
                continue
            }
            dst := ((chart.y + j) * edge + chart.x + i) * 4
            src := ((chart.y + math.clamp(j, 0, chart.h - 1)) * edge + chart.x + math.clamp(i, 0, chart.w - 1)) * 4
            for k in 0..4 {
                pixels[dst + k] = pixels[src + k]
            }
        }
    }
}

// Existing lightmap callers and native texture tools share one PNG writer.
pub fun encode(w, h: int, pixels: &list[u8]) -> string {
    switch data in png.rgba(w, h, pixels, sub: true) {
    case ok:
        return data
    case fail:
        panic(data)
    }
}

pub fun bake(set: &scenery.Set, options: Options) -> string or string {
    if options.size < 64 || options.size > 4096 || options.sky_samples < 1 || options.sun_samples < 1 || math.length(options.sun) < 0.01 {
        return fail "lightbake: проверьте разрешение, солнце и число лучей"
    }
    for lamp in &options.lamps {
        if !(lamp.radius > 0) || !(lamp.color.x >= 0 && lamp.color.y >= 0 && lamp.color.z >= 0) {
            return fail "lightbake: проверьте радиус и цвет источника"
        }
    }
    density := options.density
    boxes := solids(set)
    packed := layout(set, options.size, density, options.volume, &boxes)
    for packed.height > options.size && density > 1 {
        density *= 0.925
        packed = layout(set, options.size, density, options.volume, &boxes)
    }
    if packed.height < 1 || packed.height > options.size {
        return fail "lightbake: для этой сцены нужен атлас большего размера"
    }
    fmt.println("Charts {packed.tiles.len}   {options.size}x{packed.height}   {density} texels/m")
    tree := geometry(set, options.shadows)?
    sky, sun: list[vec3]
    dir := math.normalize(-options.sun)
    basis := math.abs(dir.y) > 0.98 ? vec3{0, 0, 1} : vec3{0, 1, 0}
    right := math.normalize(math.cross(dir, basis))
    up := math.cross(right, dir)
    for k in 0..options.sun_samples {
        a := f32(k) * 2.399963
        radius := 0.0095 * math.sqrt(f32(k) / f32(options.sun_samples))
        sun.push(math.normalize(dir + right * math.cos(a) * radius + up * math.sin(a) * radius))
    }
    for k in 0..options.sky_samples {
        a := f32(k) * 2.399963
        u := (f32(k) + 0.5) / f32(options.sky_samples)
        sky.push({math.cos(a) * math.sqrt(u), math.sin(a) * math.sqrt(u), math.sqrt(1 - u)})
    }
    cube := model.primitive_data(model.Primitive.Cube)
    plane := model.primitive_data(model.Primitive.Plane)
    pixels := iter.filled(4 * options.size * packed.height, u8(0))
    for i, c in &packed.tiles {
        p := &set.pieces[c.piece]
        face := p.form == model.Primitive.Plane ? f.surface(p, &plane, c.face) : f.surface(p, &cube, c.face)
        light(&tree, c, face, p.tint, &sky, &sun, *pixels, options.size, options.lamps)
    }
    probes: string
    for j in 0..f.GRID {
        for i in 0..f.GRID {
            origin := vec3{ (f32(i) - 63.5) * 0.5, 1.36, (f32(j) - 63.5) * 0.5}
            visibility := sample_sun(&tree, origin, &sun)
            ambient := sample_sky(&tree, origin, {0, 1, 0}, {1, 0, 0}, {0, 0, 1}, &sky)
            light_here := incident(&tree, origin, {0, 1, 0}, 0, options.lamps)
            lift := math.dot(light_here, vec3{0.2126, 0.7152, 0.0722})
            probes.push(byte(0.40 + 0.31 * visibility + 0.29 * ambient + 0.32 * lift))
        }
    }
    data := f.Atlas{version: f.VERSION, pieces: set.pieces.len, charts: packed.tiles.take(), probes: probes, png: encode(options.size, packed.height, &pixels)}
    return ok binary.encode_compact(data)
}
