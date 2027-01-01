package desktopui

import "font"
import "system"
import "engine:internal/render"
import "shape"
import "std:embed"
import "std:os"
import "std:math"
import "textgrid"

pub struct Face {
    pub font: font.Face
    pub atlas: render.Texture
    pub source: string
}

pub fun open() -> Face or string {
    return open_data(embed.file("../../../assets/fonts/Mono.ttf"))
}

pub fun close(f: *Face) {
    _ = system.texture_free(f.atlas)
}

pub fun text(c: *shape.Canvas, f: &Face, at: vec2, value: &string, size: f32 = 16, color: vec4 = {0.753, 0.792, 0.961, 1}) -> void or string {
    return font.text(*c, f.font, f.atlas, at, value, size, color)
}

pub fun cell(f: &Face, size: f32) -> f32 {
    return font.measure(f.font, "M", size).x
}

pub fun open_file(path: &string) -> Face or string {
    data := os.read_file(path, 16 * 1024 * 1024)?
    face := font.bake_data(&data, 32)?
    atlas := system.texture_r8(face.width, face.height, face.pixels)?
    return ok Face{font: face, atlas: atlas, source: data.clone()}
}

// Shared bundled terminal face; its asset path stays valid in SDK exports.
pub fun open_terminal() -> Face or string {
    source := embed.file("../../../assets/fonts/FiraMono-Regular.otf")
    face := font.bake_atlas_data(source, 32, embed.file("../../../assets/fonts/FiraMono-Regular-atlas.png"),
        embed.file("../../../assets/fonts/FiraMono-Regular-atlas.txt"))?
    atlas := system.texture_r8(face.width, face.height, face.pixels)?
    return ok Face{font: face, atlas: atlas, source: source.clone()}
}

pub fun open_terminal_bitmap(em, dpi: f32) -> Face or string {
    source := embed.file("../../../assets/fonts/FiraMono-Regular.otf")
    face := font.bake_bitmap_em_data(source, em * dpi)?
    atlas := bitmap_texture(&face)?
    return ok Face{font: face, atlas: atlas, source: source.clone()}
}

pub fun open_interface(medium: bool = false) -> Face or string {
    face: font.Face
    if medium {
        face = font.bake_inter_medium()?
    } else {
        face = font.bake_inter_default()?
    }
    atlas := system.texture_r8(face.width, face.height, face.pixels)?
    return ok Face{font: face, atlas: atlas}
}

// Font size is the em size, as in a terminal, rather than ascender+descender.
pub fun open_data(data: &string, atlas_height: f32 = 32, outlines: bool = true) -> Face or string {
    face := font.bake_data(data, atlas_height, outlines: outlines)?
    atlas := system.texture_r8(face.width, face.height, face.pixels)?
    return ok Face{font: face, atlas: atlas, source: data.clone()}
}

pub fun open_symbols(data: &string, symbols: &string, em_pixels: f32 = 64) -> Face or string {
    face := font.bake_symbols_data(data, symbols, em_pixels)?
    atlas := system.texture_r8(face.width, face.height, face.pixels)?
    return ok Face{font: face, atlas: atlas}
}

pub fun grid(f: &Face, em: f32, pixel_scale: f32 = 1, continuous: bool = false) -> textgrid.Metrics {
    scale := em * f.font.em_scale / f.font.pixel_height
    return textgrid.make(font.measure(f.font, "M", em * f.font.em_scale).x, f.font.ascent * scale, f.font.descent * scale, f.font.line_height * scale, f.font.underline_position * scale, f.font.underline_thickness * scale, pixel_scale, continuous)
}

pub fun grid_rune(c: *shape.Canvas, f: &Face, g: &textgrid.Metrics, at: vec2, code: rune, em: f32, color: vec4,
    fallback: &Face = {}) -> void or string {
    baseline: vec2 = {textgrid.snap(g, at.x), textgrid.snap(g, at.y) + g.baseline}
    if fallback.font.pixel_height > 0 && !f.font.glyphs.has(code) && fallback.font.glyphs.has(code) {
        return font.draw_rune_em(*c, fallback.font, fallback.atlas, baseline, code, em, color)
    }
    return font.draw_rune_em(*c, f.font, f.atlas, baseline, code, em, color)
}

pub fun grid_text(c: *shape.Canvas, f: &Face, g: &textgrid.Metrics, at: vec2, value: &string, em: f32, color: vec4,
    fallback: &Face = {}) -> void or string {
    x := textgrid.snap(g, at.x)
    y := textgrid.snap(g, at.y)
    column := 0
    for code in &value {
        if code == '\r' {
            continue
        }
        if code == '\n' {
            column = 0
            y += g.row
            continue
        }
        if code == '\t' {
            column += 4 - column % 4
            continue
        }
        count := textgrid.width(code)
        px := x + f32(count == 0 ? math.max(0, column - 1) : column) * g.cell
        grid_rune(*c, f, g, {px, y}, code, em, color, fallback)?
        column += count
    }
    return ok
}

pub fun grid_underline(c: *shape.Canvas, g: &textgrid.Metrics, at: vec2, cells: int, color: vec4) {
    if cells > 0 {
        shape.rect(*c, {textgrid.snap(g, at.x), textgrid.snap(g, at.y) + g.underline, f32(cells) * g.cell, g.thickness}, color)
    }
}

file fun bitmap_pixels(baked: &font.Face) -> list[u8] {
    rgba: list[u8]
    rgba.reserve(baked.pixels.len * 4)
    for coverage in &baked.pixels {
        rgba.push(255)
        rgba.push(255)
        rgba.push(255)
        rgba.push(coverage)
    }
    return rgba
}

file fun bitmap_texture(baked: &font.Face) -> render.Texture or string {
    return system.texture(baked.width, baked.height, bitmap_pixels(baked), true)
}

// One bitmap texel per physical pixel avoids scaling a small SDF between glyphs.
// Only grid clients opt in; drawing/CAD fonts keep their existing SDFs/outlines.
pub fun rasterize(f: *Face, em, dpi: f32) -> void or string {
    height := em * f.font.em_scale * dpi
    if f.font.bitmap && math.abs(f.font.pixel_height - height) < 0.001 {
        return ok
    }
    baked := font.bake_bitmap_data(f.source, height)?
    atlas := bitmap_texture(&baked)?
    _ = system.texture_free(f.atlas)
    f.font = baked
    f.atlas = atlas
    return ok
}
