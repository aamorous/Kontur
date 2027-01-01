// Custom materials retain mesh descriptors and GPU allocations separately.
// A renderer owns all pipelines. No module or caller address survives attach.
package model

import "std:embed"
import "std:reflect"
import "std:strings"
import "engine:internal/gfx"

struct SurfaceProgram {
    vertex, fragment: string
    textured, parameters, custom_vertex, camera: bool
    pipelines: gfx.Pipeline[4]
    references: int
}

struct UniformSpan {
    start, end: int
}

struct Material {
    program: handle[SurfaceProgram]
    identity: string
    bytes: list[u8]
    spans: list[UniformSpan]
    snapshot: u32
}

struct SurfaceVersion {
    material: handle[Material]
    program: handle[SurfaceProgram]
    start, size: int
    needed: int
    uniform: gfx.Range
}

struct Surfaces {
    programs: pool[SurfaceProgram]
    materials: pool[Material]
    versions: list[SurfaceVersion]
    storage: list[u8]
    used, written: int
}

file fun custom_pipeline(gpu: &gfx.Device, p: &SurfaceProgram, slot: int) -> gfx.Pipeline or string {
    blocks: list[gfx.Block]
    bindings: list[gfx.Binding]
    if p.camera {
        blocks.push({name: "KonturCamera", slot: 0})
    }
    if p.parameters {
        blocks.push({name: "KonturSettings", slot: 1})
    }
    if p.textured {
        bindings.push({name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 2, sampler_slot: 3})
    }
    alpha := (slot & 1) != 0
    return gfx.pipeline(gpu, p.vertex, p.fragment, u32(size_of(PackedVertex)), packed_attributes(),
        {
            instance_stride: u32(size_of(Instance)), blocks: blocks, bindings: bindings,
            blend: alpha ? gfx.Blend.Alpha : gfx.Blend.Opaque,
            cull: slot >= 2 ? gfx.Cull.None : gfx.Cull.Back, depth_test: true, depth_write: !alpha
    })
}

file fun find_program(s: &Surfaces, code: &embed.Program, textured, parameters, custom_vertex, camera: bool) -> handle[SurfaceProgram] {
    for key, p in &s.programs {
        if p.textured == textured && p.parameters == parameters && p.custom_vertex == custom_vertex && p.camera == camera &&
        p.vertex == code.vertex && p.fragment == code.fragment {
            return key
        }
    }
    return {}
}

file fun acquire_program(gpu: &gfx.Device, s: *Surfaces, code: &embed.Program, textured, parameters, custom_vertex, camera: bool) -> handle[SurfaceProgram] or string {
    if code.vertex.len == 0 || code.fragment.len == 0 || code.compute.len != 0 || code.vertex.len > 4294967295 || code.fragment.len > 4294967295 {
        return fail "shader.attach: нужны скомпилированные vertex и fragment для текущего устройства"
    }
    key := find_program(s, code, textured, parameters, custom_vertex, camera)
    if s.programs.has(key) {
        s.programs[key].references += 1
        return ok key
    }
    p := SurfaceProgram{
        vertex: code.vertex.clone(), fragment: code.fragment.clone(),
        textured: textured, parameters: parameters, custom_vertex: custom_vertex, camera: camera,
        pipelines: {gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline()}, references: 1
    }
    // Publish only after the default pipeline has been linked successfully.
    p.pipelines[0] = custom_pipeline(gpu, &p, 0)?
    return ok s.programs.add(p)
}

file fun destroy_program(gpu: &gfx.Device, program: &SurfaceProgram) {
    for pipeline in &program.pipelines {
        if pipeline != gfx.empty_pipeline() {
            _ = gfx.free_pipeline(gpu, pipeline)
        }
    }
}

fun close_surfaces(gpu: &gfx.Device, s: *Surfaces) {
    for _, program in &s.programs {
        destroy_program(gpu, program)
    }
    s.programs.clear()
    s.materials.clear()
    s.versions.clear()
    s.storage.clear()
}

fun drop_material(gpu: &gfx.Device, s: *Surfaces, key: handle[Material]) {
    p := s.materials[key].program
    s.materials.remove(key)
    s.programs[p].references -= 1
    if s.programs[p].references == 0 {
        destroy_program(gpu, s.programs[p])
        s.programs.remove(p)
    }
}

fun reset_surfaces(s: *Surfaces) {
    s.versions.clear()
    s.used = 0
    s.written = 0
}

// Keep one descriptor per level. The original and new handles may be
// released in either order. The dynamic ring still updates all their bounds.
file fun share_piece(r: *Renderer, original: Mesh) -> Mesh {
    piece := r.meshes[original]
    piece.material = {}
    piece.lod = {}
    piece.aspects = {}
    piece.fallback = {}
    r.allocations[piece.allocation].references += 1
    r.serial += 1
    piece.key = r.serial
    child := Mesh(r.meshes.add(piece))
    if piece.dynamic {
        r.meshes[original].next_dynamic = child
    }
    return child
}

fun share_geometry(r: *Renderer, mesh: Mesh) -> Mesh {
    source := r.meshes[mesh]
    root := share_piece(*r, mesh)
    previous := root
    prior := mesh
    for level, lod in &source.lod {
        if lod != (Mesh{}) && r.meshes.has(lod) {
            child := share_piece(*r, lod)
            r.meshes[root].lod[level] = child
            if r.meshes[prior].fallback == lod {
                r.meshes[previous].fallback = child
            }
            prior = lod
            previous = child
        }
    }
    return root
}

file fun attach_material(r: *Renderer, original: Mesh, code: &embed.Program, textured, custom_vertex, camera: bool, data: Material) -> Mesh or string {
    if !r.meshes.has(original) {
        return fail "shader.attach: устаревшая или чужая сетка"
    }
    if r.meshes[original].strand_radius > 0 {
        return fail "shader.attach: экранные линии используют специальную вершинную программу"
    }
    data.program = acquire_program(r.gpu, *r.surfaces, code, textured, data.bytes.len > 0, custom_vertex, camera)?
    root := share_geometry(*r, original)
    r.meshes[root].material = r.surfaces.materials.add(data)
    return ok root
}

pub fun attach_surface(r: *Renderer, mesh: &Mesh, code: &embed.Program, textured, custom_vertex, camera: bool) -> Mesh or string {
    return attach_material(*r, mesh, code, textured, custom_vertex, camera, {})
}

pub fun attach_surface(mesh: &Mesh, code: &embed.Program, textured, custom_vertex, camera: bool) -> Mesh or string {
    if !scene_ready() {
        return fail "shader.attach: сцена не открыта или уже занята"
    }
    return attach_surface(*implicit_scene, mesh, code, textured, custom_vertex, camera)
}

// reflect.uniform_layout is a compiler constant (offset:type[N]). Turn it
// into runs of initialized bytes once. Never upload or compare host padding.
file fun uniform_spans(layout: &string, size: int) -> list[UniformSpan] or string {
    spans: list[UniformSpan]
    start, end := 0, 0
    for field in &strings.each_split(layout, ";") {
        if field.len == 0 {
            continue
        }
        colon := strings.index(field, ":") or -1
        if colon < 1 {
            return fail "shader.attach: неверное описание поля uniform"
        }
        offset := strings.parse_int(field[0..colon])?
        if offset < end || offset >= size {
            return fail "shader.attach: неверное смещение поля uniform"
        }
        if offset > end {
            spans.push({start, end})
            start = offset
        }
        limit := field.len
        count := 1
        if array := strings.index(field, "[") {
            if array <= colon || array + 2 >= field.len {
                return fail "shader.attach: неверный массив uniform"
            }
            limit = array
            count = strings.parse_int(field[array + 1..field.len - 1])?
        }
        width: int
        switch field[colon + 1..limit] {
        case "float", "int", "uint":
            width = 4
        case "vec2":
            width = 8
        case "vec3":
            width = 12
        case "vec4":
            width = 16
        case "mat4":
            width = 64
        default:
            return fail "shader.attach: неизвестный тип поля uniform"
        }
        if count <= 0 || count > (size - offset) / width {
            return fail "shader.attach: размер поля uniform за пределами блока"
        }
        end = offset + width * count
    }
    if end == 0 {
        return fail "shader.attach: пустой блок uniform"
    }
    if start != 0 || end != size {
        spans.push({start, end})
    }
    return ok spans
}

file fun store_parameters(data: *Material, src: &list[u8]) {
    if data.spans.len == 0 {
        _ = data.bytes.copy_from(src)
        return
    }
    for span in &data.spans {
        copy_bytes(*data.bytes[span.start..span.end], src[span.start..span.end])
    }
}

fun parameter_data[T](params: &T) -> Material or string {
    // The compiler rejects owning fields, pointers, non-std140 offsets and
    // short tail padding in reflect.uniform_layout. Only POD reaches the copy.
    if size_of(T) < 16 || size_of(T) > 16384 {
        return fail "shader.attach: блок uniform должен занимать от 16 до 16384 байт"
    }
    data: Material
    data.identity = reflect.uniform_identity[T]().clone()
    data.spans = uniform_spans(reflect.uniform_layout[T](), size_of(T))?
    unsafe {
        src := ptr[u8](addr(params))
        if data.spans.len == 0 {
            data.bytes = src[0..size_of(T)].clone()
        } else {
            data.bytes.reserve(size_of(T))
            for _ in 0..size_of(T) {
                data.bytes.push(0)
            }
            store_parameters(*data, src[0..size_of(T)])
        }
    }
    return ok data
}

pub fun attach_parameters[T](r: *Renderer, mesh: &Mesh, code: &embed.Program, textured: bool, params: &T, custom_vertex, camera: bool) -> Mesh or string {
    data := parameter_data(params)?
    return attach_material(*r, mesh, code, textured, custom_vertex, camera, data)
}

pub fun attach_parameters[T](mesh: &Mesh, code: &embed.Program, textured: bool, params: &T, custom_vertex, camera: bool) -> Mesh or string {
    if !scene_ready() {
        return fail "shader.attach: сцена не открыта или уже занята"
    }
    return attach_parameters(*implicit_scene, mesh, code, textured, params, custom_vertex, camera)
}

pub fun update_parameters[T](r: *Renderer, mesh: &Mesh, params: &T) -> void or string {
    if !r.meshes.has(mesh) {
        return fail "shader.update: устаревшая или чужая сетка"
    }
    id := r.meshes[mesh].material
    if !r.surfaces.materials.has(id) {
        return fail "shader.update: у сетки нет собственного шейдера"
    }
    material := &r.surfaces.materials[id]
    if material.bytes.len != size_of(T) || material.identity != reflect.uniform_identity[T]() {
        return fail "shader.update: тип uniform не совпадает с типом параметров программы"
    }
    unsafe {
        src := ptr[u8](addr(params))
        replace_parameters(*r.surfaces, id, src[0..size_of(T)], r.queue_pending)
    }
    return ok
}

pub fun update_parameters[T](mesh: &Mesh, params: &T) -> void or string {
    if !scene_ready() {
        return fail "shader.update: сцена не открыта или уже занята"
    }
    return update_parameters(*implicit_scene, mesh, params)
}

file fun current_version(s: &Surfaces, id: handle[Material]) -> u32 {
    version := s.materials[id].snapshot
    if version != 0 && int(version) <= s.versions.len && s.versions[version - 1].material == id {
        return version
    }
    return 0
}

file fun same_parameters(material: &Material, src: &list[u8]) -> bool {
    if material.spans.len == 0 {
        for i, b in &material.bytes {
            if b != src[i] {
                return false
            }
        }
    } else {
        for span in &material.spans {
            for i in span.start..span.end {
                if material.bytes[i] != src[i] {
                    return false
                }
            }
        }
    }
    return true
}

file fun copy_bytes(dst: *list[u8], src: &list[u8]) {
    _ = dst.copy_from(src)
}

// An ordinary draw refers to the owned uniform bytes directly. Preserve a
// previous version only if an update actually changes it before submission.
file fun replace_parameters(s: *Surfaces, id: handle[Material], src: &list[u8], pending: bool) {
    version := pending ? current_version(s, id) : u32(0)
    if version != 0 {
        if same_parameters(s.materials[id], src) {
            return
        }
        end := s.written + src.len
        if end > s.storage.len {
            s.storage.reserve(end)
            for _ in s.storage.len..end {
                s.storage.push(0)
            }
        }
        copy_bytes(*s.storage[s.written..end], s.materials[id].bytes)
        s.versions[version - 1].start = s.written
        s.written = end
    }
    store_parameters(*s.materials[id], src)
    s.materials[id].snapshot = 0
}

fun capture_surface(s: *Surfaces, id: handle[Material], transparent, two_sided: bool) -> u32 or string {
    slot := (transparent ? 1 : 0) + (two_sided ? 2 : 0)
    version := current_version(s, id)
    if version != 0 {
        s.versions[version - 1].needed |= 1 << slot
        return ok version
    }
    count := s.materials[id].bytes.len
    if count > 67108864 - s.used {
        return fail "model.draw: больше 64 МиБ параметров uniform за кадр"
    }
    s.versions.push({material: id, program: s.materials[id].program, start: -1, size: count, needed: 1 << slot})
    s.used += count
    next := u32(s.versions.len)
    s.materials[id].snapshot = next
    return ok next
}

fun prepare_surfaces(gpu: &gfx.Device, s: *Surfaces) -> void or string {
    for version in &s.versions {
        if !s.programs.has(version.program) {
            return fail "model.prepare: шейдер уже освобождён"
        }
        p := *s.programs[version.program]
        for slot in 1..4 {
            if (version.needed & (1 << slot)) != 0 && p.pipelines[slot] == gfx.empty_pipeline() {
                p.pipelines[slot] = custom_pipeline(gpu, p, slot)?
            }
        }
    }
    return ok
}

fun upload_surfaces(gpu: &gfx.Device, s: *Surfaces) -> void or string {
    for version in *s.versions {
        if version.size > 0 {
            offset: u32
            if version.start >= 0 {
                offset = gfx.upload(gpu, gfx.Stream.Uniform, s.storage[version.start..version.start + version.size])?
            } else {
                if !s.materials.has(version.material) {
                    return fail "model.record: параметры уже освобождены"
                }
                offset = gfx.upload(gpu, gfx.Stream.Uniform, s.materials[version.material].bytes)?
            }
            version.uniform = {offset: offset, size: u32(version.size)}
        }
    }
    return ok
}

file fun camera_columns(m: &Matrix) -> Matrix {
    return {
        x: {m.x.x, m.y.x, m.z.x, m.w.x}, y: {m.x.y, m.y.y, m.z.y, m.w.y},
        z: {m.x.z, m.y.z, m.z.z, m.w.z}, w: {m.x.w, m.y.w, m.z.w, m.w.w}
    }
}

fun custom_draw(r: &Renderer, q: &Queued, mirror_pass: bool, camera: *gfx.Range, command: *gfx.Draw) -> void or string {
    version := &r.surfaces.versions[q.surface - 1]
    program := &r.surfaces.programs[version.program]
    slot := (q.transparent ? 1 : 0) + (q.two_sided ? 2 : 0)
    command.pipeline = program.pipelines[slot]
    if program.camera {
        if camera.size == 0 {
            // Use the unmodified full matrix. The stock vertex path uses
            // a camera-relative depth encoding only for its own shader.
            camera = gfx.uniform(r.gpu, camera_columns(mirror_pass ? r.reflection.plan.matrix : r.matrix))?
        }
        command.uniforms[0] = camera
    }
    if program.parameters {
        command.uniforms[1] = version.uniform
    }
    if program.textured {
        command.textures[2] = q.texture
        command.samplers[3] = gfx.texture_mipmapped(q.texture) ? r.mip_sampler : r.sampler
    }
    return ok
}
