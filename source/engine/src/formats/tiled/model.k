// Tiled JSON data is owned; GPU pictures belong to the caller's sprite.Store.
package tiled

import "sprite"
import "viewport"

pub const FlipH: u32 = 0x80000000
pub const FlipV: u32 = 0x40000000
pub const FlipD: u32 = 0x20000000
pub const Gid: u32 = 0x0fffffff

pub enum Orientation {
    Orthogonal
    Isometric
    Staggered
    Hexagonal
}

pub enum LayerKind {
    Tiles
    Objects
    Image
}

pub enum Shape {
    Rectangle
    Ellipse
    Point
    Polygon
    Polyline
    Text
    Tile
}

pub struct Property {
    pub name, value: string
}

pub struct Frame {
    pub tile: int
    pub duration: f32
}

pub struct Object {
    pub id: int
    pub name, class_name: string
    pub layer: int
    pub shape: Shape
    pub x, y, w, h, rotation: f32
    pub gid: u32
    pub visible: bool
    pub points: list[vec2]
    pub text: string
    pub props: list[Property]
    pub spawned: sprite.Handle
}

pub struct Tile {
    pub id: int
    pub class_name: string
    pub props: list[Property]
    pub frames: list[Frame]
    pub shapes: list[Object]
    pub image: int // one-based index into Map.images; zero means no image
    pub size: vec2
    duration: f32
    current: int
}

pub struct Tileset {
    pub name, class_name: string
    pub first_gid, count, columns, tile_w, tile_h, spacing, margin: int
    pub offset: vec2
    pub image: int
    pub props: list[Property]
    pub tiles: list[Tile]
    tile_of: map[int, int]
}

pub struct Layer {
    pub name, class_name: string
    pub kind: LayerKind
    pub visible, over: bool
    pub color: vec4
    pub offset, parallax: vec2
    pub props: list[Property]
    pub x, y, w, h: int
    pub data: list[u32]
    pub first, count, image: int
    pub repeat_x, repeat_y: bool
}

pub struct Picture {
    pub path: string
    pub image: sprite.Image
}

pub struct Map {
    pub file_name: string
    pub orientation: Orientation
    pub width, height, tile_w, tile_h: int
    pub infinite: bool
    pub background: vec4
    pub parallax_origin: vec2
    pub class_name: string
    pub props: list[Property]
    pub layers: list[Layer]
    pub tilesets: list[Tileset]
    pub objects: list[Object]
    pub images: list[Picture]
    image_of: map[string, int]
    cells: int
    animated: list[TileRef]
    pad: vec2
}

pub struct TileRef {
    pub tileset, tile: int
}

pub struct TilePicture {
    pub image: sprite.Image
    pub source: viewport.Rect
}

pub fun free(map: *Map) {
    map = {}
}
