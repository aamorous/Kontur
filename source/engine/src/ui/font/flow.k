// Greedy word wrapping over borrowed UTF-8 slices. Drawing and measurement use
// the same ranges; no temporary strings, cached owners or frame allocations.
package font

import "std:math"
import "shape"
import "engine:internal/render"

// Absolute UTF-8 byte spans, sorted by their first offset.
pub struct SizeSpan {
    pub first, last: int
    pub height: f32
}

fun first_size(sizes: &list[SizeSpan], at: int) -> int {
    first, last := 0, sizes.len
    for first < last {
        middle := (first + last) / 2
        if sizes[middle].last <= at {
            first = middle + 1
        } else {
            last = middle
        }
    }
    return first
}

fun run_height(sizes: &list[SizeSpan], cursor: *int, at: int, fallback: f32) -> f32 {
    for cursor < sizes.len && sizes[cursor].last <= at {
        cursor += 1
    }
    if cursor < sizes.len && sizes[cursor].first <= at {
        return sizes[cursor].height
    }
    return fallback
}

// Returns the visual end and the next UTF-8 offset, skipping a break space or newline.
pub fun wrap_line(f: &Face, text: &string, from: int, height, width: f32, sizes: &list[SizeSpan] = {}) -> int, int {
    end, next, _ := scan_line(f, text, from, height, width, sizes)
    return end, next
}

// Also return the width up to the chosen break. Keep the separate fallback
// advance for wrapping a face without '?' — measure skips absent glyphs.
fun scan_line(f: &Face, text: &string, from: int, height, width: f32, sizes: &list[SizeSpan] = {}) -> int, int, f32 {
    scale := height / f.pixel_height
    advance, measured, before_space: f32
    seen := false
    previous: rune = 0
    space := -1
    cursor := first_size(sizes, from)
    for offset, code in &text[from..text.len] {
        at := from + offset
        if code == '\r' {
            continue
        }
        if code == '\n' {
            return at, at + 1, math.max(f32(0), measured)
        }
        if code == ' ' {
            space = at
            before_space = measured
        }
        if sizes.len > 0 {
            scale = run_height(sizes, *cursor, at, height) / f.pixel_height
        }
        step := f.missing_advance * scale
        visible := f32(0)
        if g := glyph(f, code) {
            kern := f.kern.get(key(previous, code)) or 0
            step = (kern + g.advance) * scale
            visible = step
        }
        if advance + step > width && seen {
            if space >= from {
                return space, space + 1, math.max(f32(0), before_space)
            }
            return at, at, math.max(f32(0), measured)
        }
        advance += step
        measured += visible
        seen = true
        previous = code
    }
    return text.len, text.len, math.max(f32(0), measured)
}

// Width and tallest glyph size for a run whose sizes are in absolute byte offsets.
pub fun sized_line(f: &Face, text: &string, first, last: int, height: f32, sizes: &list[SizeSpan]) -> vec2 {
    if sizes.len == 0 {
        return {measure(f, text[first..last], height).x, height}
    }
    width, tallest := f32(0), f32(0)
    previous: rune
    cursor := first_size(sizes, first)
    for offset, code in &text[first..last] {
        if code == '\r' {
            continue
        }
        size := run_height(sizes, *cursor, first + offset, height)
        tallest = math.max(tallest, size)
        if g := glyph(f, code) {
            width += ((f.kern.get(key(previous, code)) or 0) + g.advance) * size / f.pixel_height
        }
        previous = code
    }
    return {width, tallest > 0 ? tallest : height}
}

pub fun sized_hit(f: &Face, text: &string, first, last: int, height, x: f32, sizes: &list[SizeSpan]) -> int {
    if sizes.len == 0 {
        return first + hit_x(f, text[first..last], height, x)
    }
    pen: f32
    previous: rune
    cursor := first_size(sizes, first)
    for offset, code in &text[first..last] {
        if code == '\r' {
            continue
        }
        if g := glyph(f, code) {
            size := run_height(sizes, *cursor, first + offset, height)
            step := ((f.kern.get(key(previous, code)) or 0) + g.advance) * size / f.pixel_height
            if x < pen + step * 0.5 {
                return first + offset
            }
            pen += step
        }
        previous = code
    }
    return last
}

pub fun wrapped_size(f: &Face, text: &string, height, width: f32) -> vec2 {
    if f.pixel_height <= 0 || !(height > 0) || !(width > 0) {
        return {}
    }
    from, lines := 0, 0
    widest: f32
    for {
        end, next, line_width := scan_line(f, text, from, height, width)
        widest = math.max(widest, line_width)
        lines += 1
        if next >= text.len {
            if end < next && text[next - 1] == '\n' {
                lines += 1
            }
            break
        }
        from = next
    }
    return {
        widest, f32(lines) * f.line_height * height / f.pixel_height
    }
}

pub fun text_wrapped(c: *shape.Canvas, f: &Face, atlas: &render.Texture, at: &vec2, content: &string, height, width: f32, color: &vec4) -> void or string {
    if f.pixel_height <= 0 || !(height > 0) || !(width > 0) {
        return fail "неверные размеры текста"
    }
    from := 0
    y := at.y
    for {
        end, next := wrap_line(f, content, from, height, width)
        text(*c, f, atlas, {at.x, y}, content[from..end], height, color)?
        if next >= content.len {
            break
        }
        from = next
        y += f.line_height * height / f.pixel_height
    }
    return ok
}
