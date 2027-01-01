// Isometric projection and sprite placement from core/world.odin.
package iso

import "sprite"

pub const GROUND = -1000000

// A zero-initialized Grid is the default 64x32 tile. Separate maps may have
// different tile sizes; changing one never changes another map's projection.
pub struct Grid {
    width, height: f32
}

pub fun tile_w(g: &Grid) -> f32 {
    return g.width == 0 ? f32(64) : g.width
}

pub fun tile_h(g: &Grid) -> f32 {
    return g.height == 0 ? f32(32) : g.height
}

pub fun set_tile(g: *Grid, width, height: f32) -> void or string {
    if !(width > 0 && height > 0 && width <= 1e9 && height <= 1e9) {
        return fail "iso.set_tile: размеры плитки должны быть положительными и конечными"
    }
    g = {width, height}
    return ok
}

pub fun make(width: f32 = 64, height: f32 = 32) -> Grid or string {
    g: Grid
    set_tile(*g, width, height)?
    return ok g
}

// Top/back corner of a tile; fractions address points inside the tile.
pub fun to_world(g: &Grid, tx, ty: f32, height: f32 = 0) -> vec2 {
    return {
        (tx - ty) * tile_w(g) / 2, (tx + ty) * tile_h(g) / 2 - height
    }
}

pub fun to_tile(g: &Grid, world: &vec2) -> vec2 {
    a, b := world.x / (tile_w(g) / 2), world.y / (tile_h(g) / 2)
    return {
        (a + b) / 2, (b - a) / 2
    }
}

pub fun depth(tx, ty: f32) -> int {
    return int((tx + ty) * 16)
}

// Back corner positions the image; the front tile decides its draw order.
pub fun place(g: &Grid, s: *sprite.Sprite, tx, ty: int, fx: int = 1, fy: int = 1) {
    p := to_world(g, f32(tx), f32(ty))
    s.x = p.x
    s.y = p.y
    s.z = depth(f32(tx + fx - 1), f32(ty + fy - 1)) + 8
}

pub fun create(g: &Grid, store: *sprite.Store, picture: &sprite.Image, tx, ty: int, fx: int = 1, fy: int = 1) -> sprite.Handle or string {
    h := sprite.create(*store, picture)?
    place(g, *store.items[h], tx, ty, fx, fy)
    return ok h
}

pub fun move(g: &Grid, s: *sprite.Sprite, tx, ty: f32) {
    p := to_world(g, tx, ty)
    s.x = p.x
    s.y = p.y
    s.z = depth(tx, ty)
}
