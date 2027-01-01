// Kontur handles the glyph atlas and layout. stb_truetype rasterizes TTF glyphs.
package font

import "std:os"
import "std:math"
import "std:strings"
import "std:build"
import "std:embed"
import "assets"
import "engine:internal/render"
import "shape"
import "viewport"
import kfont "./native.h"

pub struct Glyph {
    pub uv: viewport.Rect
    pub offset, size: vec2
    pub advance: f32
    pub ink: viewport.Rect
    symbol: rune
}

// An optional, square device glyph for characters missing from a small
// embedded face. The provider owns the texture. It is called only while
// drawing a visible symbol, never while measuring or wrapping a document.
pub struct Symbol {
    pub texture: render.Texture
    pub colored: bool
}

struct OutlineRange {
    first, count: int
}

struct Geometry {
    commands: list[shape.PathCommand]
    ranges: map[rune, OutlineRange]
}

pub struct Face {
    pub bitmap: bool
    pub glyphs: map[rune, Glyph]
    pub fallback: (fun(rune) -> Symbol?)?
    kern: map[int, f32]
    pub pixels: list[u8]
    pub width, height: int
    pub pixel_height, ascent, descent, line_height: f32
    pub underline_position, underline_thickness: f32
    pub em_scale: f32
    pub missing_advance: f32
    geometry: shared[Geometry]
    geometry_count: int
    weight: f32
}

pub fun empty_face() -> Face {
    return {}
}

pub fun outline_weight(f: &Face) -> f32 = f.weight

pub struct PlacedGlyph {
    pub area, uv: viewport.Rect
    baseline: vec2
    scale: f32
    outline_first, outline_count: int
    symbol: rune
}

pub struct Layout {
    bitmap: bool
    fallback: (fun(rune) -> Symbol?)?
    pub glyphs: list[PlacedGlyph]
    pub size: vec2
    pub bounds: viewport.Rect
    geometry: shared[Geometry]
    geometry_count: int
    weight: f32
}

pub fun empty_layout() -> Layout {
    return {}
}

// Cached GOST layout: identical baseline, side bearing, wrapping and alignment
// to text_em. Font commands are shared; draw_layout performs no glyph lookup.
pub fun layout_em(f: &Face, content: &string, baseline: &vec2, em: f32, box_width: f32 = 0, align: int = 0) -> Layout or string {
    if !(em > 0 && em < 1e9 && f.pixel_height > 0 && box_width >= 0 && box_width < 1e20) {
        return fail "неверные размеры текста"
    }
    out: Layout = {bitmap: f.bitmap, fallback: f.fallback, geometry: f.geometry.clone(), geometry_count: f.geometry_count, weight: f.weight}
    scale := em * f.em_scale / f.pixel_height
    y := baseline.y
    offset := 0
    for offset <= content.len {
        end := offset
        for end < content.len && content[end] != '\n' {
            end += 1
        }
        start := offset
        for start <= end {
            count, width := em_line(f, content[start..end], em, box_width)
            line := &content[start..start + count]
            x := baseline.x + (align == 1 ? (box_width - width) / 2 : align == 2 ? box_width - width : em * 0.1)
            out.size.x = math.max(out.size.x, width)
            for code in &line {
                if code == 1 || code == 2 || code == '\r' {
                    continue
                }
                if g := glyph(f, code) {
                    if g.size.x > 0 && g.size.y > 0 {
                        pen := vec2{x, y}
                        p := pen + g.offset * scale
                        span := outline_range(f, code)
                        out.glyphs.push({area: {p.x, p.y, g.size.x * scale, g.size.y * scale}, uv: g.uv, baseline: pen, scale: scale, outline_first: span.first, outline_count: span.count, symbol: g.symbol})
                    }
                    x += g.advance * em * f.em_scale / f.pixel_height
                }
            }
            y += 0.9 * em
            out.size.y += 0.9 * em
            if start + count >= end {
                break
            }
            start += count + 1
        }
        if end >= content.len {
            break
        }
        offset = end + 1
    }
    if out.glyphs.len > 0 {
        first := out.glyphs[0].area
        lo := vec2{first.x, first.y}
        hi := lo + vec2{first.w, first.h}
        for g in &out.glyphs {
            lo = {math.min(lo.x, g.area.x), math.min(lo.y, g.area.y)}
            hi = {math.max(hi.x, g.area.x + g.area.w), math.max(hi.y, g.area.y + g.area.h)}
        }
        out.bounds = {lo.x, lo.y, hi.x - lo.x, hi.y - lo.y}
    }
    return ok out
}

fun key(a: &rune, b: &rune) -> int {
    return int(a) * 0x110000 + int(b)
}

pub fun bake(path: &string, pixel_height: f32) -> Face or string {
    bytes := assets.read(path)?
    return bake_data(&bytes, pixel_height)
}

// Additional scalars can include private-use ranges from symbol fonts.
pub fun bake_data(bytes: &string, pixel_height: f32, outlines: bool = true, extra_glyphs: &string = "") -> Face or string {
    return bake_impl(bytes, pixel_height, "", "", outlines: outlines, extra_glyphs: extra_glyphs)
}

pub fun bake_inter_default() -> Face or string {
    when build.inter_medium_only {
        return bake_inter_medium()
    } else {
        return bake_atlas_data(embed.file("../../../assets/fonts/Inter-Regular.ttf"), 48,
            embed.file("../../../assets/fonts/Inter-Regular-atlas.png"), embed.file("../../../assets/fonts/Inter-Regular-atlas.txt"))
    }
}

pub fun bake_inter_medium() -> Face or string {
    return bake_atlas_data(embed.file("../../../assets/fonts/Inter-Medium.ttf"), 48,
        embed.file("../../../assets/fonts/Inter-Medium-atlas.png"), embed.file("../../../assets/fonts/Inter-Medium-atlas.txt"))
}

// Load offline SDF fields instead of rasterizing every glyph at startup.
// Extra characters absent from the packed atlas are baked from the same face.
pub fun bake_atlas_data(bytes: &string, pixel_height: f32, png: &string, metrics: &string, extra_glyphs: &string = "") -> Face or string {
    if png == "" || metrics == "" {
        return fail "нужны изображение и метрики атласа"
    }
    return bake_impl(bytes, pixel_height, png, metrics, extra_glyphs: extra_glyphs)
}

struct PackedGlyph {
    x, y, width, height, offset_x, offset_y: int
}

// File row order shared by the offline packer and runtime decoder. The DEL
// slot belongs to the original atlas format even when a face lacks the glyph.
pub fun atlas_codes(extended: bool = true, technical: bool = true) -> list[rune] {
    codes: list[rune]
    for code in 32..128 {
        codes.push(rune(code))
    }
    for code in 0x400..0x460 {
        codes.push(rune(code))
    }
    for code in &"«»—–№°×…’“”±‘„←→·≈Ø²³¹⁰⁴⁵⁶⁷⁸⁹⁻φ↔−√τΩμ∞ø≤≥≠" {
        codes.push(code)
    }
    if extended {
        for code in 0x2500..0x2600 {
            codes.push(rune(code))
        }
        for code in &"αβ₂₄⌀\xc2\xa0µÉé÷•‹›⏎�↑↓" {
            codes.push(code)
        }
        if technical {
            for code in &"Δπν‑↻" {
                codes.push(code)
            }
        }
    }
    return codes
}

fun atlas_glyphs(source: &string, pixel_height: f32, width, height: int) -> map[rune, PackedGlyph] or string {
    out: map[rune, PackedGlyph]
    lines := strings.split(source, "\n")
    header := strings.fields(lines[0])
    if header.len < 8 || header[0] != "font" || !strings.contains(lines[0], "sdf") {
        return fail "нужен SDF-атлас"
    }
    codes := atlas_codes(header.len >= 9 && header[8] == "extended", header.len >= 10 && header[9] == "technical")
    if lines.len < codes.len + 1 {
        return fail "неполные метрики атласа"
    }
    ph := strings.parse_float(header[1])?
    w := strings.parse_int(header[4])?
    h := strings.parse_int(header[5])?
    if ph != f64(pixel_height) || w != width || h != height {
        return fail "размер или высота атласа не совпадают"
    }
    for i, code in &codes {
        fields := strings.fields(lines[i + 1])
        if fields.len != 7 {
            return fail "повреждены метрики глифа"
        }
        x0 := strings.parse_int(fields[0])?
        y0 := strings.parse_int(fields[1])?
        x1 := strings.parse_int(fields[2])?
        y1 := strings.parse_int(fields[3])?
        ox := strings.parse_int(fields[4])?
        oy := strings.parse_int(fields[5])?
        if x0 < 0 || y0 < 0 || x1 < x0 || y1 < y0 || x1 > width || y1 > height || ox < -4096 || oy < -4096 || ox > 4096 || oy > 4096 {
            return fail "глиф вне атласа"
        }
        out[code] = {x0, y0, x1 - x0, y1 - y0, ox, oy}
    }
    return ok out
}

// Coverage atlas for terminal-size text. Upload as white RGBA with coverage
// in alpha (desktopui.rasterize does this), using nearest sampling at 1:1 DPI.
pub fun bake_bitmap_data(bytes: &string, pixel_height: f32) -> Face or string {
    return bake_impl(bytes, pixel_height, "", "", true)
}

fun pixel_height_for_em(bytes: &string, em_pixels: f32) -> f32 or string {
    height: f32
    unsafe {
        native := kfont.open(ptr[void](bytes), i32(bytes.len))
        if native == {} {
            return fail "шрифт не прочитан"
        }
        height = em_pixels * kfont.em_scale(native)
        kfont.close(native)
    }
    return ok height
}

pub fun bake_bitmap_em_data(bytes: &string, em_pixels: f32) -> Face or string {
    return bake_bitmap_data(bytes, pixel_height_for_em(bytes, em_pixels)?)
}

// Some symbol fonts have an em much smaller than their line height.
// Size the distance field by the em and pack only the requested glyphs.
pub fun bake_symbols_data(bytes: &string, symbols: &string, em_pixels: f32 = 64) -> Face or string {
    if symbols == "" || !(em_pixels >= 8 && em_pixels <= 96) {
        return fail "нужны символы и высота em в пределах от 8 до 96"
    }
    height := pixel_height_for_em(bytes, em_pixels)?
    return bake_impl(bytes, height, "", "", outlines: false, extra_glyphs: symbols, symbols_only: true)
}

fun bake_impl(bytes: &string, pixel_height: f32, png: &string, packed_metrics: &string, bitmap: bool = false, outlines: bool = true, extra_glyphs: &string = "", symbols_only: bool = false) -> Face or string {
    extent := bitmap && pixel_height > 96 ? 4096 : bitmap && pixel_height > 40 ? 2048 : 1024
    out: Face = {width: extent, height: extent, pixel_height: pixel_height, bitmap: bitmap}
    geometry: Geometry
    if !(pixel_height >= 8 && pixel_height <= (bitmap || symbols_only ? 512 : 96)) {
        return fail bitmap || symbols_only ? "высота шрифта: от 8 до 512" : "высота шрифта: от 8 до 96"
    }
    unsafe {
        native := kfont.open(ptr[void](bytes), i32(bytes.len))
        if native == {} {
            return fail "шрифт не прочитан"
        }
        defer kfont.close(native)
        packed: ptr[u8]
        packed_w, packed_h: i32
        packed_glyphs: map[rune, PackedGlyph]
        if png != "" {
            packed = kfont.atlas_decode(ptr[void](png), i32(png.len), addr(packed_w), addr(packed_h))
            if packed == {} {
                return fail "изображение атласа не прочитано"
            }
        }
        defer kfont.release(packed)
        if packed != {} {
            packed_glyphs = atlas_glyphs(packed_metrics, pixel_height, packed_w, packed_h)?
        }
        out.ascent = kfont.ascent(native, pixel_height)
        out.descent = kfont.descent(native, pixel_height)
        out.underline_position = kfont.underline_position(native, pixel_height)
        out.underline_thickness = kfont.underline_thickness(native, pixel_height)
        out.line_height = kfont.line_height(native, pixel_height)
        out.em_scale = kfont.em_scale(native)
        missing: kfont.glyph
        kfont.glyph_metrics(native, 0, pixel_height, addr(missing))
        out.missing_advance = missing.advance
        out.pixels.reserve(out.width * out.height)
        for i in 0..out.width * out.height {
            out.pixels.push(0)
        }
        codes: list[rune]
        if !symbols_only {
            for code in 32..127 {
                codes.push(rune(code))
            }
            for code in 0x400..0x460 {
                codes.push(rune(code))
            }
            // Native terminal UI uses box drawing, blocks, and geometric indicators.
            for code in 0x2500..0x2600 {
                codes.push(rune(code))
            }
            // Punctuation and engineering symbols used in drawings and the editor.
            // Keep the packed atlas alphabet in sync with builder/resources.k.
            for code in &"«»—–№°×…’“”±‘„←→·≈Ø²³¹⁰⁴⁵⁶⁷⁸⁹⁻φ↔−√τΩμ∞ø≤≥≠" {
                codes.push(code)
            }
            // Older packed atlases fall back to the TTF for these glyphs.
            for code in &"αβ₂₄⌀" {
                codes.push(code)
            }
            // Additional terminal labels and punctuation baked at runtime.
            for code in &{
                0xa0, 0xb5, 0xc9, 0xe9, 0xf7, 0x2022, 0x2039, 0x203a, 0x23ce, 0xfffd, 0x2191, 0x2193
            } {
                codes.push(rune(code))
            }
            for code in &"Δπν‑↻" {
                codes.push(code)
            }
        }
        for code in &extra_glyphs {
            codes.push(code)
        }
        box_scale := kfont.box_scale(native, pixel_height)
        x, y, row_h := 1, 1, 0
        present: list[rune]
        for code in &codes {
            if !kfont.has(native, i32(code)) || out.glyphs.has(code) {
                continue
            }
            present.push(code)
            metrics: kfont.glyph
            cached := packed_glyphs.get(code)
            pixels: ptr[u8]
            if old := cached {
                kfont.glyph_metrics(native, i32(code), pixel_height, addr(metrics))
                metrics.width = i32(old.width)
                metrics.height = i32(old.height)
                metrics.x = i32(old.offset_x)
                metrics.y = i32(old.offset_y)
            } else {
                pixels = bitmap ? kfont.glyph_bitmap(native, i32(code), pixel_height, addr(metrics)) : kfont.glyph_sdf(native, i32(code), pixel_height, addr(metrics))
            }
            w, h := int(metrics.width), int(metrics.height)
            if w < 0 || h < 0 || w + 2 > out.width || h + 2 > 4096 {
                kfont.release(pixels)
                return fail "глиф не помещается в атлас"
            }
            if x + w + 1 > out.width {
                x = 1
                y += row_h + 1
                row_h = 0
            }
            if y + h + 1 > 4096 || (cached == none && pixels == {} && w * h > 0) {
                kfont.release(pixels)
                return fail "атлас шрифта не поместился или не выделилась память"
            }
            // Grow only when the actual glyph rows need it. Keep the width so
            // earlier pixels stay in place; normalize all UVs after packing.
            if y + h + 1 > out.height {
                for y + h + 1 > out.height {
                    out.height *= 2
                }
                length := out.width * out.height
                out.pixels.reserve(length)
                for i in out.pixels.len..length {
                    out.pixels.push(0)
                }
            }
            if w > 0 && h > 0 {
                destination := addr(out.pixels[y * out.width + x])
                if old := cached {
                    kfont.copy_field(destination, addr(packed[old.y * int(packed_w) + old.x]), i32(out.width), packed_w, i32(w), i32(h))
                } else {
                    kfont.copy_field(destination, pixels, i32(out.width), i32(w), i32(w), i32(h))
                }
            }
            kfont.release(pixels)
            out.glyphs[code] = {uv: {f32(x), f32(y), f32(w), f32(h)},
                offset: {f32(metrics.x), f32(metrics.y)}, size: {f32(w), f32(h)}, advance: metrics.advance}
            // Outline bounds exclude SDF padding; kept for optical alignment.
            out.glyphs[code].ink = {f32(metrics.ink_x0) * box_scale, -f32(metrics.ink_y1) * box_scale,
                f32(metrics.ink_x1 - metrics.ink_x0) * box_scale, f32(metrics.ink_y1 - metrics.ink_y0) * box_scale}
            if !bitmap && outlines {
                count: i32 = 0
                vertices := kfont.outline(native, i32(code), pixel_height, addr(count))
                if count < 0 {
                    return fail "не выделилась память для контура шрифта"
                }
                geometry.ranges[code] = {geometry.commands.len, int(count)}
                for i in 0..int(count) {
                    v := vertices[i]
                    geometry.commands.push({verb: shape.PathVerb(int(v.kind) - 1), to: {v.x, v.y}, control: {v.cx, v.cy}, control2: {v.cx1, v.cy1}})
                }
                kfont.release(ptr[u8](vertices))
            }
            x += w + 1
            row_h = math.max(row_h, h)
        }
        for code in &present {
            if g := out.glyphs.get(code) {
                out.glyphs[code].uv = {g.uv.x / f32(out.width), g.uv.y / f32(out.height),
                    g.uv.w / f32(out.width), g.uv.h / f32(out.height)}
            }
        }
        if !bitmap {
            for a in &present {
                for b in &present {
                    v := kfont.kern(native, i32(a), i32(b), pixel_height)
                    if v != 0 {
                        out.kern[key(a, b)] = v
                    }
                }
            }
        }
    }
    out.geometry_count = geometry.commands.len
    out.geometry = shared[Geometry](geometry)
    return ok out
}

pub fun glyph(f: &Face, code: &rune) -> Glyph? {
    if g := f.glyphs.get(code) {
        return g
    }
    if f.fallback != none && code >= 0xA0 {
        // Variation selectors and joiners have no ink or width of their own.
        if (code >= 0xFE00 && code <= 0xFE0F) || (code >= 0x200B && code <= 0x200F) || code == 0xFEFF {
            return Glyph{}
        }
        side := f.pixel_height
        missing := f.glyphs.get('?') or Glyph{}
        return Glyph{symbol: code, uv: missing.uv, offset: {0, -f.ascent}, size: {side, side},
            advance: side, ink: {0, -f.ascent, side, side}}
    }
    return f.glyphs.get('?')
}

pub fun outline(f: &Face, code: &rune) -> &list[shape.PathCommand] {
    span := outline_range(f, code)
    if span.count == 0 {
        return {}
    }
    return f.geometry.commands[span.first..span.first + span.count]
}

fun outline_range(f: &Face, code: &rune) -> OutlineRange {
    if f.geometry_count == 0 {
        return {}
    }
    return f.geometry.ranges.get(code) or (f.geometry.ranges.get('?') or OutlineRange{})
}

fun use_outlines(c: &shape.Canvas, f: &Face, scale: f32, cache: &OutlineCache) -> bool {
    return !cache.atlas_only && f.geometry_count > 0 && scale * shape.screen_scale(c) > 2
}

fun draw_symbol(c: *shape.Canvas, provider: &(fun(rune) -> Symbol?)?, code: rune, area: &viewport.Rect, rgba: u32) -> bool {
    if get := provider {
        if sprite := get(code) {
            material := shape.current_material(c)
            shape.material(*c, render.Material.Texture)
            tint := sprite.colored ? (rgba | u32(0x00FFFFFF)) : rgba
            shape.image_rgba8(*c, sprite.texture, area, {0, 0, 1, 1}, tint)
            shape.material(*c, material)
            return true
        }
    }
    return false
}

fun draw_glyph(c: *shape.Canvas, f: &Face, g: &Glyph, code: rune, atlas: &render.Texture, baseline: &vec2, scale: f32, rgba: u32, cache: *OutlineCache, outlines: bool) {
    p := baseline + g.offset * scale
    area := viewport.Rect{p.x, p.y, g.size.x * scale, g.size.y * scale}
    if !shape.visible_rect(c, area) {
        return
    }
    if g.symbol != 0 && draw_symbol(*c, f.fallback, g.symbol, area, rgba) {
        return
    }
    if outlines {
        span := outline_range(f, code)
        if span.count > 0 {
            if cache.enabled && cached_outline(*cache, *c, f.geometry, span, atlas, baseline, scale,
                scale * shape.screen_scale(c), f.weight, rgba) != none {
                return
            }
            shape.fill_path_rgba8(*c, f.geometry.commands[span.first..span.first + span.count], rgba, baseline, scale, f.weight)
            return
        }
    }
    shape.image_rgba8(*c, atlas, area, g.uv, rgba)
}

// Sum the cached glyph advances without line layout or a visible '?' fallback.
// QET serialization uses this original TTF measure even for embedded newlines.
pub fun raw_advance_em(f: &Face, content: &string, em: f32) -> f32 {
    if f.pixel_height <= 0 || !(em > 0) {
        return 0
    }
    width := f32(0)
    for code in &content {
        g := f.glyphs.get(code)
        if value := g {
            width += value.advance
        }
        else {
            width += f.missing_advance
        }
    }
    return width * em * f.em_scale / f.pixel_height
}

pub fun measure(f: &Face, text: &string, height: f32) -> vec2 {
    if f.pixel_height <= 0 || !(height > 0) {
        return {}
    }
    scale := height / f.pixel_height
    x, w, lines := f32(0), f32(0), 1
    previous: rune = 0
    for code in &text {
        if code == '\r' {
            continue
        }
        if code == '\n' {
            w = math.max(w, x)
            x = 0
            lines += 1
            previous = 0
            continue
        }
        if g := glyph(f, code) {
            x += ((f.kern.get(key(previous, code)) or 0) + g.advance) * scale
        }
        previous = code
    }
    return {
        math.max(w, x), f32(lines) * f.line_height * scale
    }
}

pub fun text(c: *shape.Canvas, f: &Face, atlas: &render.Texture, at: &vec2, content: &string, height: f32, color: &vec4, atlas_only: bool = false) -> void or string {
    cache := OutlineCache{atlas_only: atlas_only}
    return paint_text(*cache, *c, f, atlas, at, content, height, color)
}

pub fun text_cached(cache: *OutlineCache, c: *shape.Canvas, f: &Face, atlas: &render.Texture, at: &vec2, content: &string, height: f32, color: &vec4) -> void or string {
    cache.enabled = shape.uniform_transform(c)
    return paint_text(*cache, *c, f, atlas, at, content, height, color)
}

fun paint_text(cache: *OutlineCache, c: *shape.Canvas, f: &Face, atlas: &render.Texture, at: &vec2, content: &string, height: f32, color: &vec4) -> void or string {
    if !(height > 0) || f.pixel_height <= 0 {
        return fail "неверная высота текста"
    }
    if content.len == 0 {
        return ok
    }
    scale := height / f.pixel_height
    pen := at + vec2{0, f.ascent * scale}
    outlines := use_outlines(c, f, scale, cache)
    previous: rune = 0
    rgba := render.rgba8(color)
    previous_material := shape.current_material(c)
    defer shape.material(*c, previous_material)
    shape.material(*c, f.bitmap ? render.Material.Texture : render.Material.DistanceField)
    for code in &content {
        if code == '\r' {
            continue
        }
        if code == '\n' {
            pen.x = at.x
            pen.y += f.line_height * scale
            previous = 0
            continue
        }
        if g := glyph(f, code) {
            pen.x += (f.kern.get(key(previous, code)) or 0) * scale
            if g.size.x > 0 && g.size.y > 0 {
                draw_glyph(*c, f, g, code, atlas, pen, scale, rgba, *cache, outlines)
            }
            pen.x += g.advance * scale
        }
        previous = code
    }
    return ok
}

// Build when text/font/height changes, then keep the layout with the UI/game
// object. No global cache, no UTF-8/hash/kerning lookups in draw_layout.
pub enum Align {
    Left
    Center
    Right
}

pub fun layout(f: &Face, content: &string, height: f32) -> Layout or string {
    out: Layout
    layout_into(*out, f, content, height)?
    return ok out
}

// Reuse glyph storage when a label changes; wrapping and alignment share wrap_line.
pub fun layout_into(out: *Layout, f: &Face, content: &string, height: f32, wrap: f32 = 0, align: &Align = Align.Left) -> void or string {
    if !(height > 0 && height < 1e9 && f.pixel_height > 0 && wrap >= 0 && wrap < 1e20) {
        return fail "неверные размеры текста"
    }
    out.glyphs.clear()
    out.size = {}
    out.bounds = {}
    out.bitmap = f.bitmap
    out.fallback = f.fallback
    out.geometry = f.geometry.clone()
    out.geometry_count = f.geometry_count
    out.weight = f.weight
    scale := height / f.pixel_height
    line_height := f.line_height * scale
    // The wrap width already defines the alignment box. Only a centered or
    // right-aligned unwrapped block needs to know its widest line upfront.
    natural := wrap == 0 && align == Align.Left
    block_width := wrap
    if wrap == 0 && !natural {
        block_width = measure(f, content, height).x
    }
    from, line := 0, 0
    for {
        end, next := content.len, content.len
        width: f32
        if natural {
            if offset := strings.index(content[from..content.len], "\n") {
                end = from + offset
                next = end + 1
            }
        } else {
            end, next, width = scan_line(f, content, from, height, wrap > 0 ? wrap : f32(1e30))
        }
        text := &content[from..end]
        x := align == Align.Center ? (block_width - width) / 2 : align == Align.Right ? block_width - width : f32(0)
        pen := vec2{x, f.ascent * scale + f32(line) * line_height}
        previous: rune
        for code in &text {
            if code == '\r' {
                continue
            }
            if g := glyph(f, code) {
                kern := f.kern.get(key(previous, code)) or 0
                if natural {
                    // Match measure's rounding while keeping the original pen.
                    width += (kern + g.advance) * scale
                }
                pen.x += kern * scale
                if g.size.x > 0 && g.size.y > 0 {
                    p := pen + g.offset * scale
                    span := outline_range(f, code)
                    out.glyphs.push({area: {p.x, p.y, g.size.x * scale, g.size.y * scale}, uv: g.uv, baseline: pen, scale: scale, outline_first: span.first, outline_count: span.count, symbol: g.symbol})
                }
                pen.x += g.advance * scale
            }
            previous = code
        }
        if natural {
            block_width = math.max(block_width, width)
        }
        line += 1
        if next >= content.len {
            if end < next && content[next - 1] == '\n' {
                line += 1
            }
            break
        }
        from = next
    }
    out.size = {block_width, f32(line) * line_height}
    if out.glyphs.len > 0 {
        first := out.glyphs[0].area
        lo := vec2{first.x, first.y}
        hi := lo + vec2{first.w, first.h}
        for g in &out.glyphs {
            lo = {math.min(lo.x, g.area.x), math.min(lo.y, g.area.y)}
            hi = {math.max(hi.x, g.area.x + g.area.w), math.max(hi.y, g.area.y + g.area.h)}
        }
        out.bounds = {lo.x, lo.y, hi.x - lo.x, hi.y - lo.y}
    }
    return ok
}

pub fun draw_layout(c: *shape.Canvas, layout: &Layout, atlas: &render.Texture, at: &vec2, color: &vec4) -> void or string {
    unused: OutlineCache
    _ = paint_layout(*unused, *c, layout, atlas, at, color)
    return ok
}

// Use the same glyph positions and visibility as draw_layout, with a painter's
// retained outlines. The result is the number of replayed coverage triangles.
pub fun draw_layout_cached(cache: *OutlineCache, c: *shape.Canvas, layout: &Layout,
    atlas: &render.Texture, at: &vec2, color: &vec4) -> int {
    cache.enabled = shape.uniform_transform(c)
    return paint_layout(*cache, *c, layout, atlas, at, color)
}

fun paint_layout(cache: *OutlineCache, c: *shape.Canvas, layout: &Layout,
    atlas: &render.Texture, at: &vec2, color: &vec4) -> int {
    if layout.glyphs.len == 0 || !shape.visible_rect(c, {at.x + layout.bounds.x, at.y + layout.bounds.y, layout.bounds.w, layout.bounds.h}) {
        return 0
    }
    previous_material := shape.current_material(c)
    defer shape.material(*c, previous_material)
    shape.material(*c, layout.bitmap ? render.Material.Texture : render.Material.DistanceField)
    rgba := render.rgba8(color)
    screen := layout.geometry_count > 0 ? shape.screen_scale(c) : f32(0)
    bucket := cache.enabled && screen > 0 ? outline_bucket(screen) : f32(0)
    drawn := 0
    for g in &layout.glyphs {
        area := viewport.Rect{at.x + g.area.x, at.y + g.area.y, g.area.w, g.area.h}
        if g.symbol != 0 && (!shape.visible_rect(c, area) || draw_symbol(*c, layout.fallback, g.symbol, area, rgba)) {
            continue
        }
        if g.outline_count > 0 && g.scale * screen > 2 {
            if shape.visible_rect(c, area) {
                if cache.enabled {
                    if triangles := cached_outline(*cache, *c, layout.geometry, {g.outline_first, g.outline_count}, atlas,
                        at + g.baseline, g.scale, g.scale * screen, layout.weight, rgba, g.scale * bucket) {
                        drawn += triangles
                        continue
                    }
                }
                shape.fill_path_rgba8(*c, layout.geometry.commands[g.outline_first..g.outline_first + g.outline_count], rgba, at + g.baseline, g.scale, layout.weight)
            }
        } else {
            shape.image_rgba8(*c, atlas, area, g.uv, rgba)
        }
    }
    return drawn
}

// Bake the SDF threshold once. The per-frame shader and vertex size stay the same.
// amount offsets the normalized distance (0.03 for semibold, 0.06 for bold).
pub fun weighted(base: &Face, amount: f32) -> Face {
    out := base.clone()
    adjust_weight(*out, amount)
    return out
}

pub fun adjust_weight(f: *Face, amount: f32) {
    offset := int(math.round((0.5 + amount) * 255)) - 128
    f.weight += f32(offset) / 16 // The same 128/PADDING signed-distance slope.
    if offset != 0 && f.pixels.len > 0 {
        unsafe {
            kfont.shift_field(addr(f.pixels[0]), i32(f.pixels.len), i32(math.clamp(offset, -255, 255)))
        }
    }
}

// Drawing text uses the TTF em size and first baseline with Qt/GOST kerning disabled.
// Control codes 1 and 2 toggle bold spans. Submit text directly to Canvas.
pub fun measure_em(f: &Face, content: &string, em: f32) -> vec2 {
    if f.pixel_height <= 0 || !(em > 0) {
        return {}
    }
    scale := em * f.em_scale / f.pixel_height
    x, w := f32(0), f32(0)
    lines := 1
    for code in &content {
        if code == '\r' || code == 1 || code == 2 {
            continue
        }
        if code == '\n' {
            w = math.max(w, x)
            x = 0
            lines += 1
            continue
        }
        if g := glyph(f, code) {
            x += g.advance * scale
        }
    }
    if content.len > 0 && content[content.len - 1] == '\n' {
        lines -= 1
    }
    return {
        math.max(w, x), f32(lines) * 0.9 * em
    }
}

// Keep the byte offset and advance at the last ASCII space. A long first
// word stays intact. Each line scans through at most one following word.
fun em_line(f: &Face, line: &string, em, box_width: f32) -> int, f32 {
    if !(box_width > 0) {
        return line.len, measure_em(f, line, em).x
    }
    room := box_width - 8
    scale := f.pixel_height > 0 && em > 0 ? em * f.em_scale / f.pixel_height : f32(0)
    last := -1
    width, before_space: f32
    for i, code in &line {
        if code == ' ' {
            if last > 0 && math.max(f32(0), width) > room {
                return last, before_space
            }
            last = i
            before_space = math.max(f32(0), width)
        }
        if code == '\r' || code == 1 || code == 2 {
            continue
        }
        if g := glyph(f, code) {
            width += g.advance * scale
        }
    }
    if last > 0 && math.max(f32(0), width) > room {
        return last, before_space
    }
    return line.len, math.max(f32(0), width)
}

pub fun text_em(c: *shape.Canvas, f: &Face, atlas: &render.Texture, baseline: &vec2, content: &string, em: f32, color: &vec4, box_width: f32 = 0, align: int = 0, underline: bool = false, pixel: f32 = 1, bold_face: &Face = {}, bold_atlas: &render.Texture = {}, atlas_only: bool = false) -> void or string {
    unused: OutlineCache = {atlas_only: atlas_only}
    return paint_em(*unused, *c, f, atlas, baseline, content, em, color, box_width, align, underline, pixel, bold_face, bold_atlas)
}

// Use a painter-owned cache for repeated high-magnification drawing. Layout,
// clipping, wrapped and bold runs use the same path as ordinary text_em.
pub fun text_em_cached(cache: *OutlineCache, c: *shape.Canvas, f: &Face, atlas: &render.Texture, baseline: &vec2, content: &string, em: f32, color: &vec4, box_width: f32 = 0, align: int = 0, underline: bool = false, pixel: f32 = 1, bold_face: &Face = {}, bold_atlas: &render.Texture = {}) -> void or string {
    cache.enabled = shape.uniform_transform(c)
    return paint_em(*cache, *c, f, atlas, baseline, content, em, color, box_width, align, underline, pixel, bold_face, bold_atlas)
}

fun paint_em(cache: *OutlineCache, c: *shape.Canvas, f: &Face, atlas: &render.Texture, baseline: &vec2, content: &string, em: f32, color: &vec4, box_width: f32, align: int, underline: bool, pixel: f32, bold_face: &Face, bold_atlas: &render.Texture) -> void or string {
    if !(em > 0) || f.pixel_height <= 0 {
        return fail "неверная высота текста"
    }
    if content.len == 0 {
        return ok
    }
    previous_material := shape.current_material(c)
    defer shape.material(*c, previous_material)
    rgba := render.rgba8(color)
    y := baseline.y
    offset := 0
    bold := false
    scale := em * f.em_scale / f.pixel_height
    outlines := use_outlines(c, f, scale, cache)
    for offset <= content.len {
        end := offset
        for end < content.len && content[end] != '\n' {
            end += 1
        }
        start := offset
        for start <= end {
            count, width := em_line(f, content[start..end], em, box_width)
            line := &content[start..start + count]
            x := baseline.x + (align == 1 ? (box_width - width) / 2 : align == 2 ? box_width - width : em * 0.1)
            begin := x
            shape.material(*c, f.bitmap ? render.Material.Texture : render.Material.DistanceField)
            for code in &line {
                if code == 1 {
                    bold = true
                    continue
                }
                if code == 2 {
                    bold = false
                    continue
                }
                if code == '\r' {
                    continue
                }
                alternate := bold && bold_face.pixel_height > 0
                if alternate {
                    shape.material(*c, bold_face.bitmap ? render.Material.Texture : render.Material.DistanceField)
                    glyph_em(*c, bold_face, bold_atlas, {x, y}, code, em, rgba, *cache)
                } else {
                    shape.material(*c, f.bitmap ? render.Material.Texture : render.Material.DistanceField)
                }
                // Positioning uses the normal face, including bold/upright runs.
                if g := glyph(f, code) {
                    if !alternate && g.size.x > 0 && g.size.y > 0 {
                        draw_glyph(*c, f, g, code, atlas, {x, y}, scale, rgba, *cache, outlines)
                    }
                    x += g.advance * em * f.em_scale / f.pixel_height
                }
            }
            if underline && x > begin {
                shape.material(*c, render.Material.Texture)
                shape.line(*c, {begin, y + 0.12 * em}, {x, y + 0.12 * em}, math.max(pixel, em * 0.06), color)
            }
            y += 0.9 * em
            if start + count >= end {
                break
            }
            start += count + 1
        }
        if end >= content.len {
            break
        }
        offset = end + 1
    }
    return ok
}

// Render one already-positioned scalar at the baseline, as used by fixed-cell grids.
pub fun draw_rune_em(c: *shape.Canvas, f: &Face, atlas: &render.Texture, baseline: &vec2, code: rune, em: f32, color: &vec4) -> void or string {
    if !(em * f.em_scale > 0) || f.pixel_height <= 0 {
        return fail "неверная высота текста"
    }
    previous := shape.current_material(c)
    shape.material(*c, f.bitmap ? render.Material.Texture : render.Material.DistanceField)
    unused: OutlineCache
    glyph_em(*c, f, atlas, baseline, code, em, render.rgba8(color), *unused)
    shape.material(*c, previous)
    return ok
}

// Does not change the baseline or allocate a layout.
fun glyph_em(c: *shape.Canvas, f: &Face, atlas: &render.Texture, baseline: &vec2, code: &rune, em: f32, rgba: u32, cache: *OutlineCache) {
    scale := em * f.em_scale / f.pixel_height
    if g := glyph(f, code) {
        if g.size.x > 0 && g.size.y > 0 {
            outlines := use_outlines(c, f, scale, cache)
            draw_glyph(*c, f, g, code, atlas, baseline, scale, rgba, *cache, outlines)
        }
    }
}

pub fun measure_box_em(f: &Face, content: &string, em: f32, box_width: f32) -> vec2 {
    widest := f32(0)
    lines := 0
    offset := 0
    for offset <= content.len {
        end := offset
        for end < content.len && content[end] != '\n' {
            end += 1
        }
        start := offset
        for start <= end {
            count, width := em_line(f, content[start..end], em, box_width)
            widest = math.max(widest, width)
            lines += 1
            if start + count >= end {
                break
            }
            start += count + 1
        }
        if end >= content.len {
            break
        }
        offset = end + 1
        if offset == content.len {
            break
        }
    }
    return {
        widest, f32(lines) * 0.9 * em
    }
}

pub fun ink_em(f: &Face, content: &string, em: f32) -> viewport.Rect? {
    if f.pixel_height <= 0 {
        return none
    }
    scale := em * f.em_scale / f.pixel_height
    pen: vec2
    lo, hi := vec2{1e9, 1e9}, vec2{-1e9, -1e9}
    for code in &content {
        if code == 1 || code == 2 || code == '\r' {
            continue
        }
        if code == '\n' {
            pen.x = 0
            pen.y += em * 0.9
            continue
        }
        if g := glyph(f, code) {
            if g.ink.w > 0 || g.ink.h > 0 {
                a := pen + vec2{g.ink.x, g.ink.y} * scale
                b := a + vec2{g.ink.w, g.ink.h} * scale
                lo = {math.min(lo.x, a.x), math.min(lo.y, a.y)}
                hi = {math.max(hi.x, b.x), math.max(hi.y, b.y)}
            }
            pen.x += g.advance * scale
        }
    }
    if hi.x < lo.x {
        return none
    }
    return viewport.Rect{lo.x, lo.y, hi.x - lo.x, hi.y - lo.y}
}

// Return a UTF-8 byte boundary nearest the horizontal caret position.
pub fun hit_x(f: &Face, text: &string, height, x: f32) -> int {
    if f.pixel_height <= 0 || height <= 0 {
        return 0
    }
    scale := height / f.pixel_height
    pen: f32
    previous: rune
    for index, code in &text {
        if code == '\n' {
            return index
        }
        if g := glyph(f, code) {
            advance := ((f.kern.get(key(previous, code)) or 0) + g.advance) * scale
            if x < pen + advance * 0.5 {
                return index
            }
            pen += advance
        }
        previous = code
    }
    return text.len
}
