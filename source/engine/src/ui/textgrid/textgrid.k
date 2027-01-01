// Terminal-style geometry in logical units, snapped in physical pixels.
package textgrid

import "std:math"

pub struct Metrics {
    pub cell, row, baseline, underline, thickness, scale: f32
    pub continuous: bool
}

pub fun make(advance, ascent, descent, height, underline, thickness: f32, pixel_scale: f32 = 1, continuous: bool = false) -> Metrics {
    scale := pixel_scale > 0 ? pixel_scale : f32(1)
    if continuous {
        row := math.max(1 / scale, math.max(ascent + descent, height))
        return {cell: math.max(1 / scale, advance), row: row, baseline: ascent, underline: ascent + underline,
            thickness: math.max(1 / scale, thickness), scale: scale, continuous: true}
    }
    base := math.ceil(ascent * scale)
    rows := math.max(base + math.ceil(descent * scale), math.ceil(height * scale))
    rows = math.max(rows, 1)
    under := math.clamp(base + math.round(underline * scale), 0, rows - 1)
    stroke := math.clamp(math.round(thickness * scale), 1, rows - under)
    return {
        cell: math.max(1, math.round(advance * scale)) / scale, row: rows / scale, baseline: base / scale, underline: under / scale, thickness: stroke / scale, scale: scale
    }
}

pub fun snap(m: &Metrics, value: f32) -> f32 {
    return m.continuous ? value : math.round(value * m.scale) / m.scale
}

pub fun width(code: rune) -> int {
    n := int(code)
    if n == 0 || n == 0x200d || (n >= 0x300 && n <= 0x36f) || (n >= 0xfe00 && n <= 0xfe0f) || (n >= 0x1ab0 && n <= 0x1aff) || (n >= 0x1dc0 && n <= 0x1dff) || (n >= 0x20d0 && n <= 0x20ff) || (n >= 0xfe20 && n <= 0xfe2f) {
        return 0
    }
    if (n >= 0x1100 && n <= 0x115f) || n == 0x2329 || n == 0x232a || (n >= 0x2e80 && n <= 0xa4cf && n != 0x303f) || (n >= 0xac00 && n <= 0xd7a3) || (n >= 0xf900 && n <= 0xfaff) || (n >= 0xfe10 && n <= 0xfe19) || (n >= 0xfe30 && n <= 0xfe6f) || (n >= 0xff00 && n <= 0xff60) || (n >= 0xffe0 && n <= 0xffe6) || (n >= 0x1f300 && n <= 0x1faff) || (n >= 0x20000 && n <= 0x3fffd) {
        return 2
    }
    return 1
}

pub fun advance(code: rune, column: int) -> int =
code == '\t' ? 4 - column % 4 : code == '\r' || code == '\n' ? 0 : width(code)

pub fun columns(value: &string, start: int = 0) -> int {
    column := start
    for code in &value {
        column += advance(code, column)
    }
    return column - start
}

// Hit the nearest caret boundary, including the middle of a tab or wide rune.
pub fun byte_at(value: &string, at: f32) -> int {
    column := 0
    for offset, code in &value {
        step := advance(code, column)
        if step > 0 && at < f32(column) + f32(step) * 0.5 {
            return offset
        }
        column += step
    }
    return value.len
}

pub fun rows(m: &Metrics, height: f32) -> int {
    return math.max(0, int(math.floor(height / m.row)))
}
