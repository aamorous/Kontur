// UI borders occupy device pixels inside their box. A sub-unit viewport must
// not turn the border into a line that misses all fragment sample centres.
package shape

import "std:math"
import "viewport"

pub fun pixel_rect_lines(c: *Canvas, area: &viewport.Rect, color: &vec4, pixel_scale: f32 = 1) {
    if !(pixel_scale > 0) || !(area.w > 0) || !(area.h > 0) {
        return
    }
    width := math.min(1 / pixel_scale, math.min(area.w, area.h) / 2)
    rect(*c, {area.x, area.y, area.w, width}, color)
    rect(*c, {area.x, area.y + area.h - width, area.w, width}, color)
    if area.h > width * 2 {
        rect(*c, {area.x, area.y + width, width, area.h - width * 2}, color)
        rect(*c, {area.x + area.w - width, area.y + width, width, area.h - width * 2}, color)
    }
}
