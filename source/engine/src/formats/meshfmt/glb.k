package meshfmt

import "std:json"
import "std:math"
import "std:crypto"

struct OAsset {
    version, generator: string
}

struct ONode {
    name: string
    mesh: int
}

struct OPrimitive {
    attributes: map[string, int]
    indices, material: int
}

struct OMesh {
    primitives: list[OPrimitive]
}

struct OPbr {
    baseColorFactor: f32[4]
    metallicFactor, roughnessFactor: f32
}

struct OPbrTextured {
    baseColorFactor: f32[4]
    metallicFactor, roughnessFactor: f32
    baseColorTexture: OTextureRef
}

struct OTextureRef {
    index: int
}

struct OTexture {
    source: int
}

struct OImage {
    bufferView: int
    mimeType: string
}

struct OMaterial {
    pbrMetallicRoughness: json.Raw
    alphaMode: string
}

// GLB's core image formats. Keep the original compressed bytes instead of
// decoding/re-encoding images or depending on a machine-local texture path.
fun glb_image_mime(data: &string) -> string or string {
    if data.len >= 8 && data[0] == 137 && data[1..8] == "PNG\r\n\x1a\n" {
        return ok "image/png"
    }
    if data.len >= 3 && data[0] == 255 && data[1] == 216 && data[2] == 255 {
        return ok "image/jpeg"
    }
    return fail "GLB: текстура должна быть изображением PNG или JPEG"
}

fun write_uv(doc: *ODoc, bin: *string, values: &list[vec2]) -> int {
    offset := bin.len
    lo := vec2{3.402823466e38, 3.402823466e38}
    hi := -lo
    for uv in &values {
        lo = {math.min(lo.x, uv.x), math.min(lo.y, uv.y)}
        hi = {math.max(hi.x, uv.x), math.max(hi.y, uv.y)}
        put_f32(*bin, uv.x)
        put_f32(*bin, uv.y)
    }
    index := doc.accessors.len
    view_index := doc.bufferViews.len
    glb_buffer_view(*doc, offset, bin.len - offset, 34962)
    doc.accessors.push({bufferView: view_index, componentType: 5126, count: values.len, type: "VEC2", min: {f64(lo.x), f64(lo.y)}, max: {f64(hi.x), f64(hi.y)}})
    return index
}

struct OAccessor {
    bufferView, componentType, count: int
    type: string
    min, max: list[f64]
    normalized: bool `json:"normalized,omitempty"`
}

struct OView {
    buffer, byteOffset, byteLength, target: int
}

struct OImageView {
    buffer, byteOffset, byteLength: int
}

struct OBuffer {
    byteLength: int
}

struct ODoc {
    asset: OAsset
    scene: int
    scenes: list[GScene]
    nodes: list[json.Raw]
    meshes: list[json.Raw]
    materials: list[OMaterial]
    accessors: list[OAccessor]
    bufferViews: list[json.Raw]
    buffers: list[OBuffer]
}

fun glb_copy_image(bytes: &string) -> string {
    return bytes.clone()
}

fun glb_buffer_view(doc: *ODoc, offset, length: int, target: int = 0) {
    if target == 0 {
        doc.bufferViews.push({text: json.encode(OImageView{byteOffset: offset, byteLength: length})})
    }
    else {
        doc.bufferViews.push({text: json.encode(OView{byteOffset: offset, byteLength: length, target: target})})
    }
}

fun write_vectors(doc: *ODoc, bin: *string, vectors: &list[vec3], turn: fun(&vec3) -> vec3, scale: f32 = 1) -> int or string {
    lo := vec3{3.402823466e38, 3.402823466e38, 3.402823466e38}
    hi := -lo
    offset := bin.len
    for value in &vectors {
        v := turn(value) * scale
        if !finite(v) {
            return fail "преобразование модели дало не конечную координату"
        }
        lo = {math.min(lo.x, v.x), math.min(lo.y, v.y), math.min(lo.z, v.z)}
        hi = {math.max(hi.x, v.x), math.max(hi.y, v.y), math.max(hi.z, v.z)}
        put_vec3(*bin, v)
    }
    index := doc.accessors.len
    view_index := doc.bufferViews.len
    glb_buffer_view(*doc, offset, bin.len - offset, 34962)
    doc.accessors.push({bufferView: view_index, componentType: 5126, count: vectors.len, type: "VEC3", min: {f64(lo.x), f64(lo.y), f64(lo.z)}, max: {f64(hi.x), f64(hi.y), f64(hi.z)}})
    return ok index
}

pub fun write_glb(parts: &list[Part], turn: fun(&vec3) -> vec3, read: &(fun(&string) -> string or string)? = none, generator: &string = "Kontur", meters_per_unit: f32 = 1) -> string or string {
    if !(meters_per_unit > 0 && meters_per_unit <= 3.402823466e38) {
        return fail "GLB: задайте положительный масштаб"
    }
    return write_glb_data(parts, turn, read, generator, {}, meters_per_unit)
}

fun write_glb_data(parts: &list[Part], turn: fun(&vec3) -> vec3, read: &(fun(&string) -> string or string)?, generator: &string, clip: &RigidClip, meters_per_unit: f32 = 1, skin: &Skin = {}, parents: &list[int] = {}, compact: bool = false) -> string or string {
    if parts.len == 0 {
        return fail "в модели нет деталей"
    }
    doc: ODoc = {asset: {version: "2.0", generator: generator.clone()}}
    roots: GScene
    bin: string
    textures: list[OTexture]
    images: list[OImage]
    originals: list[OPrimitive]
    separate := clip.tracks.len == 0 && skin.joints.len == 0
    image_cache: map[string, int]
    file_cache: map[string, int]
    image_bytes := 0
    for i, part in &parts {
        validate(part)?
        position := write_vectors(*doc, *bin, part.pos, turn, meters_per_unit)?
        attributes: map[string, int]
        attributes["POSITION"] = position
        if part.nrm.len == part.pos.len {
            attributes["NORMAL"] = write_vectors(*doc, *bin, part.nrm, turn)?
        }
        if part.uv.len == part.pos.len {
            attributes["TEXCOORD_0"] = write_uv(*doc, *bin, part.uv)
        }
        if part.colors.len > 0 {
            for color in &part.colors {
                for k in 0..4 {
                    if color[k] < 0 || color[k] > 1 {
                        return fail "GLB: цвет вершины за пределами диапазона 0..1"
                    }
                }
            }
            attributes["COLOR_0"] = compact ? packed_colors(*doc, *bin, part.colors) : motion_samples(*doc, *bin, part.colors, 4)
        }
        texture_index := -1
        if part.texture_data != none || part.texture_path != "" {
            if part.uv.len != part.pos.len {
                return fail "GLB: у текстуры нет UV для каждой вершины"
            }
            if part.texture_data == none && part.texture_path != "" {
                texture_index = file_cache.get(part.texture_path) or -1
            }
            if texture_index < 0 {
                bytes: string
                if embedded := part.texture_data.clone() {
                    bytes = glb_copy_image(embedded)
                }
                else {
                    reader := read or return fail "GLB: задайте read для сохранения внешней текстуры"
                    bytes = reader(part.texture_path)?
                }
                if bytes.len == 0 || bytes.len > 67108864 {
                    return fail "GLB: изображение должно быть не больше 64 МиБ"
                }
                key := crypto.hex(crypto.sha256(&bytes))
                texture_index = image_cache.get(key) or -1
                if texture_index < 0 {
                    mime := glb_image_mime(&bytes)?
                    if bytes.len > 67108864 - image_bytes {
                        return fail "GLB: больше 64 МиБ изображений"
                    }
                    image_bytes += bytes.len
                    texture_index = textures.len
                    // Each following accessor and image starts on a four-byte boundary.
                    for bin.len % 4 != 0 {
                        bin.push(u8(0))
                    }
                    image_view := doc.bufferViews.len
                    glb_buffer_view(*doc, bin.len, bytes.len)
                    bin.push(bytes)
                    for bin.len % 4 != 0 {
                        bin.push(u8(0))
                    }
                    images.push({bufferView: image_view, mimeType: mime})
                    textures.push({source: images.len - 1})
                    image_cache[key] = texture_index
                }
                if part.texture_path != "" {
                    file_cache[part.texture_path] = texture_index
                }
            }
        }
        offset := bin.len
        lo: u32 = 4294967295
        hi: u32
        short := compact && part.pos.len <= 65535
        for index in &part.idx {
            if short {
                put_short(*bin, int(index))
            } else {
                put_u32(*bin, index)
            }
            lo = math.min(lo, index)
            hi = math.max(hi, index)
        }
        index := doc.accessors.len
        view_index := doc.bufferViews.len
        glb_buffer_view(*doc, offset, bin.len - offset, 34963)
        if bin.len % 4 == 2 {
            put_short(*bin, 0)
        }
        doc.accessors.push({bufferView: view_index, componentType: short ? 5123 : 5125, count: part.idx.len, type: "SCALAR", min: {f64(lo)}, max: {f64(hi)}})
        primitive := OPrimitive{attributes: attributes, indices: index, material: i}
        if separate {
            doc.meshes.push({text: json.encode(OMesh{primitives: {primitive}})})
        } else {
            originals.push(primitive)
        }
        metallic := f32(part.surface_metalness) / 255
        roughness := 1 - f32(part.surface_gloss) / 255
        pbr := json.encode(OPbr{baseColorFactor: {part.color.x, part.color.y, part.color.z, part.color.w}, metallicFactor: metallic, roughnessFactor: roughness})
        if texture_index >= 0 {
            pbr = json.encode(OPbrTextured{baseColorFactor: {part.color.x, part.color.y, part.color.z, part.color.w}, metallicFactor: metallic, roughnessFactor: roughness, baseColorTexture: {index: texture_index}})
        }
        doc.materials.push({pbrMetallicRoughness: {text: pbr}, alphaMode: part.color.w < 0.99 ? "BLEND" : "OPAQUE"})
        if separate {
            doc.nodes.push({text: json.encode(ONode{name: part.name.clone(), mesh: i})})
            roots.nodes.push(i)
        }
    }
    motion: string
    skins: list[OSkin]
    if clip.tracks.len > 0 {
        motion = glb_motion(*doc, *bin, *roots, clip, &originals)?
        if clip.skins.len > 0 {
            bind_motion_skins(*doc, *bin, *roots, *skins, clip, &originals)?
        }
    } else if skin.joints.len > 0 {
        bind_rest_skin(*doc, *bin, *roots, *skins, skin, parents, &originals, compact)?
    }
    doc.scenes.push(roots)
    doc.buffers.push({byteLength: bin.len})
    js := json.encode(doc)
    if motion != "" {
        js = "{js[0..js.len-1]},\"animations\":[{motion}]}}".clone()
    }
    if skins.len > 0 {
        js = "{js[0..js.len-1]},\"skins\":{json.encode(skins)}}}".clone()
    }
    if images.len > 0 {
        js = "{js[0..js.len-1]},\"textures\":{json.encode(textures)},\"images\":{json.encode(images)}}}".clone()
    }
    jpad, bpad := (4 - js.len % 4) % 4, (4 - bin.len % 4) % 4
    length := 12 + 8 + js.len + jpad + 8 + bin.len + bpad
    if u64(length) > 4294967295 {
        return fail "слишком большая модель для GLB"
    }
    out: string
    put_u32(*out, 0x46546c67)
    put_u32(*out, 2)
    put_u32(*out, u32(length))
    put_u32(*out, u32(js.len + jpad))
    put_u32(*out, 0x4e4f534a)
    out.push(js)
    for _ in 0..jpad {
        out.push(u8(32))
    }
    put_u32(*out, u32(bin.len + bpad))
    put_u32(*out, 0x004e4942)
    out.push(bin)
    for _ in 0..bpad {
        out.push(u8(0))
    }
    return ok out
}
