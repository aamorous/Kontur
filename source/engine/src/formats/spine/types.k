// Spine's published JSON format, implemented independently of Esoteric's runtime.
package spine

import "sprite"
import "engine:internal/render"

pub struct BoneData {
    pub name: string
    pub parent: int
    pub length, x, y, rotation, scale_x, scale_y, shear_x, shear_y: f32
}

pub struct SlotData {
    pub name, attachment: string
    pub bone: int
    pub color: vec4
    pub blend: render.Blend
}

pub struct Page {
    pub path: string
    pub image: sprite.Image
}

pub struct Region {
    pub name: string
    pub page: int
    pub x, y, w, h, orig_w, orig_h, off_x, off_y: f32
    pub rotate: bool
}

pub enum AttachmentKind {
    Region
    Mesh
}

pub struct Attachment {
    pub region: vec4
    pub name: string
    pub kind: AttachmentKind
    pub page: int
    pub color: vec4
    pub corners, uv4: vec2[4]
    pub uvs: list[vec2]
    pub triangles: list[u16]
    pub vertices: list[f32]
    pub weighted: bool
}

pub struct SkinEntry {
    pub slot: int
    pub name: string
    pub attachment: int
}

pub struct Skin {
    pub name: string
    pub entries: list[SkinEntry]
    table: list[map[string, int]]
}

pub enum TimelineKind {
    Rotate
    Translate
    TranslateX
    TranslateY
    Scale
    ScaleX
    ScaleY
    Shear
    ShearX
    ShearY
    Attachment
    RGBA
    RGB
    Alpha
}

pub enum Curve {
    Linear
    Stepped
    Bezier
}

pub struct Key {
    pub time: f32
    pub values: vec4
    pub name: string
    pub curve: Curve
    pub bezier: vec4[4]
}

pub struct Timeline {
    pub kind: TimelineKind
    pub target: int
    pub keys: list[Key]
}

pub struct Animation {
    pub name: string
    pub duration: f32
    pub timelines: list[Timeline]
}

pub struct Data {
    pub file_name: string
    pub version3: bool
    pub bones: list[BoneData]
    pub slots: list[SlotData]
    pub pages: list[Page]
    pub regions: list[Region]
    pub attachments: list[Attachment]
    pub skins: list[Skin]
    pub animations: list[Animation]
    pub warnings: list[string]
    default_skin: int
}

pub struct Bone {
    pub x, y, rotation, scale_x, scale_y, shear_x, shear_y, a, b, c, d, wx, wy: f32
}

pub struct Slot {
    pub color: vec4
    pub attachment: int
}

pub struct Skeleton {
    pub bones: list[Bone]
    pub slots: list[Slot]
    pub skin: int
    pub x, y, scale, speed: f32
    pub flip_x: bool
    pub color: vec4
    pub animation: int
    pub time: f64
    pub loop: bool
    scratch: list[vec2]
}
