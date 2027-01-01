package font

import "shape"
import kfont "./native.h"

pub struct VectorGlyph {
    pub commands: list[shape.PathCommand]
    pub advance: f32
}

pub fun vector_valid(data: &string) -> bool {
    if data.len > 16 * 1024 * 1024 {
        return false
    }
    unsafe {
        native := kfont.vector_open(ptr[u8](data), i32(data.len))
        if native == {} {
            return false
        }
        kfont.close(native)
        return true
    }
}

// The native face borrows data for this call only.
pub fun vector_glyphs(data: &string, content: &string) -> map[rune, VectorGlyph] or string {
    if data.len > 16 * 1024 * 1024 {
        return fail "Шрифт больше 16 МиБ"
    }
    result: map[rune, VectorGlyph]
    unsafe {
        native := kfont.vector_open(ptr[u8](data), i32(data.len))
        if native == {} {
            return fail "Нужен шрифт TrueType с контурами glyf"
        }
        defer kfont.close(native)
        for code in &content {
            if code == '\n' || code == '\r' || code == '\t' || code == 1 || code == 2 || result.has(code) {
                continue
            }
            count: i32
            g: VectorGlyph
            vertices := kfont.vector_glyph(native, i32(code), addr(count), addr(g.advance))
            if vertices == {} {
                return fail "В шрифте отсутствует или не поддерживается знак «{code}»"
            }
            for i in 0..int(count) {
                v := vertices[i]
                g.commands.push({verb: shape.PathVerb(int(v.kind) - 1), to: {v.x, v.y}, control: {v.cx, v.cy}})
            }
            kfont.release(ptr[u8](vertices))
            result[code] = g.take()
        }
    }
    return ok result
}
