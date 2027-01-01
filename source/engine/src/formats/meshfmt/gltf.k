// glTF 2/GLB: scene nodes, transforms, indexed triangles and material base colour.
package meshfmt

import "std:json"
import "std:strings"
import "std:crypto"
import "std:math"
import "std:os"
import "std:url"

struct GBuffer {
    byteLength: int
    uri: string
}

struct GView {
    buffer, byteOffset, byteLength, byteStride: int
}

struct GSparse {
    count: int
}

struct GAccessor {
    bufferView: int?
    byteOffset, componentType, count: int
    type: string
    normalized: bool
    sparse: GSparse?
}

struct GPrimitive {
    attributes: map[string, int]
    indices, material, mode: int?
}

struct GMesh {
    name: string
    primitives: list[GPrimitive]
}

struct GTextureRef {
    index: int?
    texCoord: int
}

struct GTexture {
    source: int?
}

struct GImage {
    uri, mimeType: string
    bufferView: int?
}

struct GPbr {
    baseColorFactor: list[f32]
    metallicFactor, roughnessFactor: f32?
    baseColorTexture: GTextureRef
}

struct GMaterial {
    pbrMetallicRoughness: GPbr
    alphaMode: string
}

struct GNode {
    name: string
    mesh, skin: int?
    matrix, translation, scale, rotation: list[f32]
    children: list[int]
}

struct GScene {
    nodes: list[int]
}

struct GAsset {
    generator: string
}

struct GDoc {
    asset: GAsset
    scene: int
    buffers: list[GBuffer]
    bufferViews: list[GView]
    accessors: list[GAccessor]
    meshes: list[GMesh]
    skins: list[GSkin]
    materials: list[GMaterial]
    textures: list[GTexture]
    images: list[GImage]
    nodes: list[GNode]
    scenes: list[GScene]
}

struct GImageSource {
    path, key: string
    bytes: shared[string]?
    ready: bool
}

struct GLoadBudget {
    nodes, vertices, indices, image_bytes: int
}

struct GExternalPath {
    prefix: string
    parts: list[string]
}

// Decode URI bytes once, then validate the resulting local path. Percent
// escapes cannot hide a drive/scheme, separator, control character or traversal.
fun gltf_uri_bytes(uri: &string) -> string or string {
    if uri == "" || uri.len > 4096 || strings.contains(uri, "?") || strings.contains(uri, "#") {
        return fail "glTF: неверный внешний URI"
    }
    out := url.decode_percent(uri) or return fail "glTF: неверное кодирование URI"
    for i in 0..out.len {
        c := out[i]
        if c < 32 || c == 127 || c == ':' || c == '\\' {
            return fail "glTF: внешний URI должен быть относительным путём"
        }
    }
    if out.starts("/") {
        return fail "glTF: абсолютный внешний URI запрещён"
    }
    return ok out
}

// Trusted file/root paths may be absolute or relative, on Unix or Windows.
// Normalisation is lexical: archive materialisation already rejects symlinks.
fun gltf_file_path(path: &string) -> GExternalPath or string {
    if path.len > 32768 {
        return fail "glTF: слишком длинный путь модели"
    }
    for c in &path {
        if c < 32 || c == 127 {
            return fail "glTF: неверный путь модели"
        }
    }
    normalized := strings.replace(path, "\\", "/")
    out: GExternalPath
    start := 0
    if normalized.len >= 2 && normalized[1] == ':' {
        letter := normalized[0]
        if !((letter >= 'A' && letter <= 'Z') || (letter >= 'a' && letter <= 'z')) || normalized.len < 3 || normalized[2] != '/' {
            return fail "glTF: неверный путь диска"
        }
        out.prefix = normalized[0..3].clone()
        start = 3
    } else if normalized.starts("//") {
        out.prefix = "//"
        start = 2
    } else if normalized.starts("/") {
        out.prefix = "/"
        start = 1
    }
    for part in &strings.split(normalized[start..], "/") {
        if part == "" || part == "." {
            continue
        }
        if part == ".." {
            if out.parts.len > 0 && out.parts[out.parts.len - 1] != ".." {
                out.parts.remove(out.parts.len - 1)
            }
            else if out.prefix == "" {
                out.parts.push("..")
            }
            else {
                return fail "glTF: путь выходит за корень"
            }
        } else {
            if strings.contains(part, ":") {
                return fail "glTF: неверный путь модели"
            }
            out.parts.push(part.clone())
        }
    }
    return ok out
}

fun gltf_external_path(file, uri, root: &string) -> string or string {
    relative := gltf_uri_bytes(uri)?
    base := gltf_file_path(os.path_dir(file))?
    allowed := gltf_file_path(root == "" ? os.path_dir(file) : root)?
    insensitive := allowed.prefix != "" && allowed.prefix != "/"
    same_prefix := insensitive ? strings.to_lower(base.prefix) == strings.to_lower(allowed.prefix) : base.prefix == allowed.prefix
    if !same_prefix || base.parts.len < allowed.parts.len {
        return fail "glTF: модель находится вне разрешённой папки"
    }
    for i in 0..allowed.parts.len {
        same := insensitive ? strings.to_lower(base.parts[i]) == strings.to_lower(allowed.parts[i]) : base.parts[i] == allowed.parts[i]
        if !same {
            return fail "glTF: модель находится вне разрешённой папки"
        }
    }
    for part in &strings.split(&relative, "/") {
        if part == "" || part == "." {
            continue
        }
        if part == ".." {
            if base.parts.len <= allowed.parts.len {
                return fail "glTF: внешний URI выходит за папку модели"
            }
            base.parts.remove(base.parts.len - 1)
        } else {
            base.parts.push(part.clone())
        }
    }
    joined := strings.join(base.parts, "/")
    if base.prefix == "" {
        return ok joined == "" ? ".".clone() : joined.take()
    }
    return ok "{base.prefix}{joined}".clone()
}

fun image_source(doc: &GDoc, buffers: &list[string], file, root: &string, image: int, budget: *GLoadBudget) -> GImageSource or string {
    src := (doc.images[image]).clone()
    if src.uri != "" && !strings.starts(src.uri, "data:") {
        path := gltf_external_path(file, src.uri, root)?
        return ok {path: path, ready: true}
    }
    data: string
    if src.uri != "" {
        comma := strings.index(src.uri, ",") or return fail "glTF: неверный data URI картинки"
        data = crypto.unbase64(src.uri[comma + 1..])?
    }
    else {
        vi := src.bufferView or -1
        if vi < 0 || vi >= doc.bufferViews.len {
            return fail "glTF: нет image bufferView"
        }
        v := doc.bufferViews[vi]
        if v.buffer < 0 || v.buffer >= buffers.len || v.byteOffset < 0 || v.byteLength < 0 || v.byteOffset > buffers[v.buffer].len || v.byteLength > buffers[v.buffer].len - v.byteOffset {
            return fail "glTF: image bufferView вне буфера"
        }
        unsafe {
            data = buffers[v.buffer][v.byteOffset..v.byteOffset + v.byteLength].clone()
        }
    }
    if data.len > 67108864 - budget.image_bytes {
        return fail "glTF: больше 64 МиБ изображений"
    }
    budget.image_bytes += data.len
    digest := crypto.hex(crypto.sha256(&data))
    return ok {bytes: shared[string](data.take()), key: digest, ready: true}
}

fun gltf_chunks(data: &string) -> (&string, &string) or string {
    if data.len < 4 || data[0] != 103 || data[1] != 108 || data[2] != 84 || data[3] != 70 {
        return ok {data, ""}
    }
    if data.len < 20 || u32le(data, 4) != 2 || u64(u32le(data, 8)) != u64(data.len) {
        return fail "GLB обрезан или имеет неверный заголовок"
    }
    js: &string
    bin: &string
    at := 12
    for at < data.len {
        if data.len - at < 8 {
            return fail "GLB обрезан"
        }
        length, kind := int(u32le(data, at)), u32le(data, at + 4)
        at += 8
        if length > data.len - at || length % 4 != 0 {
            return fail "GLB: неверная длина части"
        }
        if kind == 0x4e4f534a {
            if js != "" || at != 20 {
                return fail "GLB: неверная часть JSON"
            }
            unsafe {
                js = data[at..at + length]
            }
        } else if kind == 0x004e4942 {
            if bin != "" {
                return fail "GLB: повторная часть BIN"
            }
            unsafe {
                bin = data[at..at + length]
            }
        }
        at += length
    }
    if js == "" {
        return fail "GLB: нет части JSON"
    }
    return ok {js, bin}
}

fun accessor_data(doc: &GDoc, buffers: &list[string], ai, width: int) -> (&string, int, int) or string {
    if ai < 0 || ai >= doc.accessors.len {
        return fail "glTF: нет accessor"
    }
    a := (doc.accessors[ai]).clone()
    vi := a.bufferView or -1
    if vi < 0 || vi >= doc.bufferViews.len || a.sparse != none {
        return fail "glTF: sparse/сжатый accessor не поддерживается"
    }
    v := doc.bufferViews[vi]
    if v.buffer < 0 || v.buffer >= buffers.len {
        return fail "glTF: нет буфера"
    }
    buffer := &buffers[v.buffer]
    if v.byteOffset < 0 || v.byteOffset > buffer.len || v.byteLength < 0 || v.byteLength > buffer.len - v.byteOffset || a.byteOffset < 0 || a.byteOffset > v.byteLength {
        return fail "glTF: диапазон буфера вне файла"
    }
    stride := v.byteStride == 0 ? width : v.byteStride
    available := v.byteLength - a.byteOffset
    if stride < width || a.count < 0 || (a.count > 0 && (available < width || a.count - 1 > (available - width) / stride)) {
        return fail "glTF: accessor обрезан или имеет неверный шаг"
    }
    from := v.byteOffset + a.byteOffset
    unsafe {
        return ok {buffer[from..v.byteOffset + v.byteLength], stride, a.count}
    }
}

// KHR_mesh_quantization normals use SNORM. glTF 2 also allows UNORM
// texture coordinates. accessor_data checks every strided range up front.
fun vector_value(data: &string, at, bytes: int, signed: bool) -> f32 {
    if bytes == 4 {
        return f32le(data, at)
    }
    raw := int(data[at])
    if bytes == 2 {
        raw |= int(data[at + 1]) << 8
    }
    span := bytes == 2 ? 65536 : 256
    if !signed {
        return f32(raw) / f32(span - 1)
    }
    if raw >= span / 2 {
        raw -= span
    }
    // -128 and -127 both denote -1, likewise -32768 and -32767.
    return math.max(f32(-1), f32(raw) / f32(span / 2 - 1))
}

// glTF 2.0 vertex colours and skin weights share the same component types.
fun unit_width(a: &GAccessor) -> int {
    if a.componentType == 5126 && !a.normalized {
        return 4
    }
    if !a.normalized {
        return 0
    }
    return a.componentType == 5121 ? 1 : a.componentType == 5123 ? 2 : 0
}

fun vertex_colors(doc: &GDoc, buffers: &list[string], ai, n: int) -> list[vec4] or string {
    if ai < 0 || ai >= doc.accessors.len {
        return fail "glTF: missing COLOR_0 accessor"
    }
    a := &doc.accessors[ai]
    width := unit_width(a)
    channels := a.type == "VEC3" ? 3 : a.type == "VEC4" ? 4 : 0
    if width == 0 || channels == 0 || a.count != n {
        return fail "glTF: expected RGB or RGBA colours (float, UNORM8 or UNORM16) per vertex"
    }
    data, stride, count := accessor_data(doc, buffers, ai, channels * width)?
    colors: list[vec4]
    colors.reserve(count)
    for i in 0..count {
        c: vec4 = {1, 1, 1, 1}
        for k in 0..channels {
            v := vector_value(data, i * stride + k * width, width, false)
            if !(v >= 0 && v <= 1) {
                return fail "glTF: invalid COLOR_0 component"
            }
            c[k] = v
        }
        colors.push(c)
    }
    return ok colors
}

fun float_vectors(doc: &GDoc, buffers: &list[string], ai: int, normal: bool = false) -> list[vec3] or string {
    if ai < 0 || ai >= doc.accessors.len {
        return fail "glTF: нет списка точек"
    }
    a := (doc.accessors[ai]).clone()
    // KHR_mesh_quantization stores positions relative to the node. Decode
    // to its local space first, then let visit_node apply the hierarchy.
    signed := a.componentType == 5120 || a.componentType == 5122
    integer := signed || (!normal && (a.componentType == 5121 || a.componentType == 5123))
    if (a.componentType != 5126 && !(integer && a.normalized)) || a.type != "VEC3" {
        return fail "glTF: точки в неподдерживаемом виде (сжатие Draco?)"
    }
    bytes := a.componentType == 5126 ? 4 : a.componentType <= 5121 ? 1 : 2
    data, stride, count := accessor_data(doc, buffers, ai, 3 * bytes)?
    if count > 4194304 {
        return fail "glTF: больше 4 Ми точек в accessor"
    }
    out: list[vec3]
    out.reserve(count)
    for i in 0..count {
        at := i * stride
        out.push({vector_value(data, at, bytes, signed), vector_value(data, at + bytes, bytes, signed), vector_value(data, at + bytes * 2, bytes, signed)})
    }
    return ok out
}

fun gltf_indices(doc: &GDoc, buffers: &list[string], ai: int) -> list[u32] or string {
    if ai < 0 || ai >= doc.accessors.len {
        return fail "glTF: нет списка индексов"
    }
    a := (doc.accessors[ai]).clone()
    if a.type != "SCALAR" || (a.componentType != 5121 && a.componentType != 5123 && a.componentType != 5125) {
        return fail "glTF: неподдерживаемый тип индексов"
    }
    size := a.componentType == 5121 ? 1 : a.componentType == 5123 ? 2 : 4
    data, stride, count := accessor_data(doc, buffers, ai, size)?
    if count > 12582912 {
        return fail "glTF: больше 12 Ми индексов в accessor"
    }
    out: list[u32]
    out.reserve(count)
    for i in 0..count {
        at := i * stride
        value := u32(data[at])
        if size >= 2 {
            value |= u32(data[at + 1]) << 8
        }
        if size == 4 {
            value |= u32(data[at + 2]) << 16 | u32(data[at + 3]) << 24
        }
        out.push(value)
    }
    return ok out
}

fun node_local(node: &GNode) -> mat4 or string {
    if node.matrix.len != 0 {
        if node.matrix.len != 16 {
            return fail "glTF: матрица узла должна содержать 16 чисел"
        }
        m: mat4
        for i in 0..16 {
            m[i / 4][i % 4] = node.matrix[i]
        }
        return ok m
    }
    t: vec3
    s := vec3{1, 1, 1}
    q := quat{0, 0, 0, 1}
    if node.translation.len != 0 {
        if node.translation.len != 3 {
            return fail "glTF: translation должна содержать 3 числа"
        }
        t = {node.translation[0], node.translation[1], node.translation[2]}
    }
    if node.scale.len != 0 {
        if node.scale.len != 3 {
            return fail "glTF: scale должен содержать 3 числа"
        }
        s = {node.scale[0], node.scale[1], node.scale[2]}
    }
    if node.rotation.len != 0 {
        if node.rotation.len != 4 {
            return fail "glTF: rotation должен содержать 4 числа"
        }
        q = {node.rotation[0], node.rotation[1], node.rotation[2], node.rotation[3]}
    }
    return ok math.trs(t, q, s)
}

fun mesh_normal_matrix(m: &mat4) -> mat3 {
    a := math.mat3_of(m)
    determinant := math.determinant(a)
    if math.abs(determinant) < 1e-12 {
        return a
    }
    return {
        math.cross(a.y, a.z) / determinant, math.cross(a.z, a.x) / determinant, math.cross(a.x, a.y) / determinant
    }
}

fun visit_node(doc: &GDoc, buffers: &list[string], file, root: &string, parts: *list[Part], path: *list[bool], index: int, parent: &mat4, depth: int, images: *list[GImageSource], budget: *GLoadBudget) -> void or string {
    if budget.nodes >= 100000 {
        return fail "glTF: больше 100000 посещений узлов"
    }
    budget.nodes += 1
    if index < 0 || index >= doc.nodes.len {
        return fail "glTF: индекс узла вне сцены"
    }
    if depth > 64 || path[index] {
        return fail "glTF: цикл или слишком глубокая иерархия узлов"
    }
    path[index] = true
    defer path[index] = false
    node := &doc.nodes[index]
    local := node_local(node)?
    transform := parent * local
    mi := node.mesh or -1
    if mi >= 0 {
        if mi >= doc.meshes.len {
            return fail "glTF: нет mesh узла"
        }
        mesh := &doc.meshes[mi]
        label := node.name != "" ? node.name : mesh.name != "" ? mesh.name : file
        normal := mesh_normal_matrix(transform)
        for primitive in &mesh.primitives {
            mode := primitive.mode or 4
            if mode != 4 {
                continue
            }
            position_index := primitive.attributes.get("POSITION") or -1
            pos := float_vectors(doc, buffers, position_index)?
            ni := primitive.attributes.get("NORMAL") or -1
            normals := float_vectors(doc, buffers, ni, normal: true) or {}
            if normals.len != pos.len {
                normals = {}
            }
            ii := primitive.indices or -1
            indices: list[u32]
            if ii >= 0 {
                indices = gltf_indices(doc, buffers, ii)?
            }
            else {
                for i in 0..pos.len {
                    indices.push(u32(i))
                }
            }
            if indices.len < 3 {
                continue
            }
            if parts.len >= 16384 || pos.len > 4194304 - budget.vertices || indices.len > 12582912 - budget.indices {
                return fail "glTF: превышен бюджет частей/вершин/индексов"
            }
            budget.vertices += pos.len
            budget.indices += indices.len
            p: Part = {name: label.clone(), color: Grey, pos: pos, nrm: normals, idx: indices}
            if color_index := primitive.attributes.get("COLOR_0") {
                p.colors = vertex_colors(doc, buffers, color_index, p.pos.len)?
            }
            if uv_index := primitive.attributes.get("TEXCOORD_0") {
                if uv_index < 0 || uv_index >= doc.accessors.len {
                    return fail "glTF: нет accessor для TEXCOORD_0"
                }
                uv := &doc.accessors[uv_index]
                unorm := uv.normalized && (uv.componentType == 5121 || uv.componentType == 5123)
                if (uv.componentType != 5126 && !unorm) || uv.type != "VEC2" || uv.count != p.pos.len {
                    return fail "glTF: TEXCOORD_0 должен быть VEC2 (float, UNORM8 или UNORM16) на каждую вершину"
                }
                width := uv.componentType == 5121 ? 1 : uv.componentType == 5123 ? 2 : 4
                bytes, stride, count := accessor_data(doc, buffers, uv_index, 2 * width)?
                p.uv.reserve(count)
                for n in 0..count {
                    u := vector_value(bytes, n * stride, width, false)
                    v := vector_value(bytes, n * stride + width, width, false)
                    p.uv.push({u, v})
                }
            }
            material := primitive.material or -1
            if material >= 0 && material < doc.materials.len {
                pbr := &doc.materials[material].pbrMetallicRoughness
                metallic := pbr.metallicFactor or f32(1)
                roughness := pbr.roughnessFactor or f32(1)
                if !(metallic >= 0 && metallic <= 1 && roughness >= 0 && roughness <= 1) {
                    return fail "glTF: коэффициенты материала должны быть от 0 до 1"
                }
                p.surface_metalness = u8(metallic * 255 + 0.5)
                p.surface_gloss = u8((1 - roughness) * 255 + 0.5)
                color := &doc.materials[material].pbrMetallicRoughness.baseColorFactor
                if color.len == 0 {
                    p.color = {1, 1, 1, 1}
                }
                else if color.len == 4 {
                    p.color = {color[0], color[1], color[2], color[3]}
                } else {
                    return fail "glTF: baseColorFactor должен содержать четыре числа"
                }
                texture := doc.materials[material].pbrMetallicRoughness.baseColorTexture.index or -1
                if texture >= 0 {
                    mode := &doc.materials[material].alphaMode
                    if mode != "" && mode != "OPAQUE" {
                        return fail "glTF: текстурный alphaMode {mode} пока не поддерживается; нужен непрозрачный материал"
                    }
                    if doc.materials[material].pbrMetallicRoughness.baseColorTexture.texCoord != 0 {
                        return fail "glTF: baseColorTexture поддерживает только TEXCOORD_0"
                    }
                    if texture >= doc.textures.len {
                        return fail "glTF: texture вне списка"
                    }
                    image := doc.textures[texture].source or -1
                    if image < 0 || image >= doc.images.len {
                        return fail "glTF: image вне списка"
                    }
                    if !images[image].ready {
                        source := image_source(doc, buffers, file, root, image, *budget)?
                        images[image] = source
                    }
                    p.texture_path = images[image].path.clone()
                    p.texture_key = images[image].key.clone()
                    p.texture_data = images[image].bytes.clone()
                }
            }
            for v in *p.pos {
                v = (transform * vec4{v.x, v.y, v.z, 1}).xyz
            }
            for v in *p.nrm {
                v = normal * v
                length := math.length(v)
                if length > 0 {
                    v /= length
                }
            }
            validate(&p)?
            parts.push(p)
        }
    }
    for child in &node.children {
        visit_node(doc, buffers, file, root, *parts, *path, child, transform, depth + 1, *images, *budget)?
    }
    return ok
}

pub struct GltfScene {
    pub parts: list[Part]
    pub generator: string
}

pub fun read_gltf(data, name: &string, read: &(fun(&string) -> string or string)? = none, root: &string = "") -> list[Part] or string {
    scene := load_gltf(data, name, read, root)?
    return ok scene.parts.take()
}

pub fun load_gltf(data, name: &string, read: &(fun(&string) -> string or string)? = none, root: &string = "") -> GltfScene or string {
    js, bin := gltf_chunks(data)?
    doc: GDoc
    json.decode(js, *doc)?
    if doc.nodes.len > 100000 || doc.images.len > 4096 || doc.buffers.len > 4096 {
        return fail "glTF: слишком много узлов/изображений/буферов"
    }
    images: list[GImageSource]
    for _ in 0..doc.images.len {
        images.push({})
    }
    budget: GLoadBudget
    bytes_total := 0
    buffers: list[string]
    for i, buffer in &doc.buffers {
        raw: string
        if buffer.uri == "" && i == 0 {
            raw = bin.clone()
        }
        else {
            comma := strings.index(buffer.uri, ",") or -1
            if buffer.uri.starts("data:") && comma >= 0 {
                raw = crypto.unbase64(buffer.uri[comma + 1..])?
            }
            else {
                path := gltf_external_path(name, buffer.uri, root)?
                reader := read or return fail "glTF ссылается на отдельный файл (.bin): задайте read или сохраните .glb"
                raw = reader(&path)?
            }
        }
        if buffer.byteLength < 0 || buffer.byteLength > raw.len {
            return fail "glTF: буфер обрезан"
        }
        if raw.len > 268435456 - bytes_total {
            return fail "glTF: больше 256 МиБ буферов"
        }
        bytes_total += raw.len
        buffers.push(raw.take())
    }
    parts: list[Part]
    path: list[bool]
    for _ in 0..doc.nodes.len {
        path.push(false)
    }
    if doc.scene >= 0 && doc.scene < doc.scenes.len {
        for root_index in &doc.scenes[doc.scene].nodes {
            visit_node(&doc, &buffers, name, root, *parts, *path, root_index, math.identity4(), 0, *images, *budget)?
        }
    } else {
        children: list[bool]
        for _ in 0..doc.nodes.len {
            children.push(false)
        }
        for node in &doc.nodes {
            for child in &node.children {
                if child >= 0 && child < children.len {
                    children[child] = true
                }
            }
        }
        for i in 0..doc.nodes.len {
            if !children[i] {
                visit_node(&doc, &buffers, name, root, *parts, *path, i, math.identity4(), 0, *images, *budget)?
            }
        }
    }
    if parts.len == 0 {
        return fail "в glTF нет треугольников"
    }
    return ok {parts: parts.take(), generator: doc.asset.generator.take()}
}
