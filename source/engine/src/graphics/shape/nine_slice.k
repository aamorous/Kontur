// Fixed corners and shared edges; sides/centre can stretch or repeat.
package shape

import "std:math"
import "engine:internal/render"
import "viewport"

pub struct NineSlice {
    pub texture: render.Texture
    pub size: vec2
    pub borders: vec4 // left, top, right, bottom in source pixels
    pub uv: viewport.Rect
    pub scale: f32
    pub tile: bool
}

pub fun nine_slice(c: *Canvas, patch: &NineSlice, area: &viewport.Rect, tint: &vec4 = {1, 1, 1, 1}, snap: bool = true) {
    // Validate and budget the complete command before changing the Canvas.
    // The void drawing API treats invalid/oversized patches as empty draws.
    if !(patch.size.x > 0 && patch.size.x <= 1e8 && patch.size.y > 0 && patch.size.y <= 1e8 && area.w > 0 && area.w <= 1e8 && area.h > 0 && area.h <= 1e8 && math.abs(area.x) <= 1e12 && math.abs(area.y) <= 1e12 && math.abs(patch.scale) <= 1e8) {
        return
    }
    for i in 0..4 {
        if !(math.abs(patch.borders[i]) <= 1e8 && math.abs(tint[i]) <= 1e8) {
            return
        }
    }
    for i in 0..2 {
        if !(math.abs(c.state.transform.offset[i]) <= 1e30) {
            return
        }
        for p in &vec2[2] {
            {
                area.x, area.y
            }, {area.x + area.w, area.y + area.h}
        } {
            if !(math.abs(f64(p.x) * f64(c.state.transform.x[i])) <= 1e30 && math.abs(f64(p.y) * f64(c.state.transform.y[i])) <= 1e30) {
                return
            }
        }
    }
    uv := patch.uv
    if uv.w == 0 && uv.h == 0 {
        uv = {0, 0, 1, 1}
    }
    if !(math.abs(uv.x) <= 1e8 && math.abs(uv.y) <= 1e8 && math.abs(uv.w) > 0 && math.abs(uv.w) <= 1e8 && math.abs(uv.h) > 0 && math.abs(uv.h) <= 1e8) {
        return
    }
    borders := patch.borders
    for i in 0..4 {
        borders[i] = math.max(borders[i], f32(0))
    }
    if borders.x + borders.z > patch.size.x {
        k := patch.size.x / (borders.x + borders.z)
        borders.x *= k
        borders.z *= k
    }
    if borders.y + borders.w > patch.size.y {
        k := patch.size.y / (borders.y + borders.w)
        borders.y *= k
        borders.w *= k
    }
    scale := math.max(patch.scale, f32(1))
    left, top := borders.x * scale, borders.y * scale
    right, bottom := borders.z * scale, borders.w * scale
    if left + right > area.w {
        factor := area.w / (left + right)
        left *= factor
        right *= factor
    }
    if top + bottom > area.h {
        factor := area.h / (top + bottom)
        top *= factor
        bottom *= factor
    }
    sx: f32[4] = {uv.x, uv.x + borders.x / patch.size.x * uv.w, uv.x + (1 - borders.z / patch.size.x) * uv.w, uv.x + uv.w}
    sy: f32[4] = {uv.y, uv.y + borders.y / patch.size.y * uv.h, uv.y + (1 - borders.w / patch.size.y) * uv.h, uv.y + uv.h}
    dx: f32[4] = {area.x, area.x + left, area.x + area.w - right, area.x + area.w}
    dy: f32[4] = {area.y, area.y + top, area.y + area.h - bottom, area.y + area.h}
    if snap {
        for i in 0..4 {
            dx[i] = math.round(dx[i])
            dy[i] = math.round(dy[i])
        }
    }
    columns, rows: int[3] = {1, 1, 1}, {1, 1, 1}
    if patch.tile {
        tw := (patch.size.x - borders.x - borders.z) * scale
        th := (patch.size.y - borders.y - borders.w) * scale
        if tw > 0 && dx[2] > dx[1] {
            n := math.ceil(f64(dx[2] - dx[1]) / f64(tw))
            if !(n >= 1 && n <= 65536) {
                return
            }
            columns[1] = int(n)
        }
        if th > 0 && dy[2] > dy[1] {
            n := math.ceil(f64(dy[2] - dy[1]) / f64(th))
            if !(n >= 1 && n <= 65536) {
                return
            }
            rows[1] = int(n)
        }
        total := 0
        for row in 0..3 {
            for col in 0..3 {
                if dx[col + 1] <= dx[col] || dy[row + 1] <= dy[row] || sx[col + 1] == sx[col] || sy[row + 1] == sy[row] {
                    continue
                }
                count := columns[col] * rows[row]
                if count > 65536 - total {
                    return
                }
                total += count
            }
        }
    }
    previous := c.state.material
    c.state.material = render.Material.Texture
    rgba := render.rgba8(tint)
    for row in 0..3 {
        for col in 0..3 {
            w, h := dx[col + 1] - dx[col], dy[row + 1] - dy[row]
            u, v := sx[col + 1] - sx[col], sy[row + 1] - sy[row]
            if w <= 0 || h <= 0 || u == 0 || v == 0 {
                continue
            }
            tw := patch.tile && col == 1 ? (patch.size.x - borders.x - borders.z) * scale : w
            th := patch.tile && row == 1 ? (patch.size.y - borders.y - borders.w) * scale : h
            if tw <= 0 || th <= 0 {
                continue
            }
            for y in 0..rows[row] {
                for x in 0..columns[col] {
                    // Integer iteration avoids a non-progressing floating-point loop.
                    ox := math.min(f32(f64(x) * f64(tw)), w)
                    oy := math.min(f32(f64(y) * f64(th)), h)
                    pw, ph := math.min(tw, w - ox), math.min(th, h - oy)
                    if pw <= 0 || ph <= 0 {
                        continue
                    }
                    image_rgba8(*c, patch.texture, {dx[col] + ox, dy[row] + oy, pw, ph}, {sx[col], sy[row], u * pw / tw, v * ph / th}, rgba)
                }
            }
        }
    }
    c.state.material = previous
}
