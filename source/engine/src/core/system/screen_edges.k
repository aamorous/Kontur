// Window obstructions are physical pixels at the host boundary and logical
// drawing/input units here. Querying this fixed-size snapshot allocates nothing.
package system

when build.os == "macos" {
    @c("flag", "-framework", "Security", "-framework", "CoreFoundation")
}
when build.os == "ios" {
    @c("flag", "-framework", "Security", "-framework", "CoreFoundation")
}
when build.os == "linux" {
    @c("lib", "X11", "Xi", "dl", "pthread")
    @c("flag", "-D_POSIX_C_SOURCE=200809L")
}

import "std:math"
import "viewport"
import boot "../../internal/platform/bootstrap.h"

pub struct ScreenEdges {
    pub insets: vec4 // top, right, bottom, left
    pub corner_radius: f32
    // Logical drawing/input units per horizontal physical millimetre. Android
    // uses the display's reported xdpi; hosts without it use the 96dpi standard.
    pub horizontal_pixels_per_mm: f32
    pub mobile: bool
    pub count: int
    pub cutouts: viewport.Rect[4]
    pub keyboard_top: f32
    pub status_top: f32 // visible Android status-bar inset
    pub status_reserve_top: f32 // Android top system-bar space even when hidden
    pub navigation_sides: vec2 // Android left and right insets excluding the camera cutout
}

pub fun screen_edges() -> ScreenEdges {
    surface := screen()
    if surface.scale <= 0 || surface.width <= 0 || surface.height <= 0 {
        return {}
    }
    raw: f32[29]
    unsafe {
        boot.ke_screen_edges(addr(raw[0]))
    }
    result: ScreenEdges = {mobile: raw[6] > 0, horizontal_pixels_per_mm: 96 / 25.4}
    when build.os == "android" {
        for i in 0..2 {
            side := raw[27 + i] / surface.scale
            if side > 0 && side < surface.width / 2 {
                result.navigation_sides[i] = side
            }
        }
        top := raw[24] / surface.scale
        if top > 0 && top < surface.height / 2 {
            result.keyboard_top = top
        }
        status := raw[25] / surface.scale
        if status > 0 && status < surface.height / 2 {
            result.status_top = status
        }
        reserve := raw[26] / surface.scale
        if reserve > 0 && reserve < surface.height / 2 {
            result.status_reserve_top = reserve
        }
    }
    if raw[7] > 0 && raw[7] <= 64 {
        result.horizontal_pixels_per_mm = raw[7] / surface.scale
    }
    for i in 0..4 {
        bound := i == 0 || i == 2 ? surface.height : surface.width
        value := raw[i] / surface.scale
        if value > 0 && value < bound / 2 {
            result.insets[i] = value
        }
    }
    radius := raw[4] / surface.scale
    if radius > 0 && radius < math.min(surface.width, surface.height) / 2 {
        result.corner_radius = radius
    }
    read_cutouts(*result, raw, surface)
    return result
}

fun read_cutouts(result: *ScreenEdges, raw: &f32[29], surface: &viewport.View) {
    result.count = 0
    count := raw[5] >= 0 && raw[5] <= 4 ? int(raw[5]) : 0
    for i in 0..count {
        at := 8 + i * 4
        box: viewport.Rect = {raw[at] / surface.scale, raw[at + 1] / surface.scale,
            raw[at + 2] / surface.scale, raw[at + 3] / surface.scale}
        // A cutout can extend past the display or the window's origin.
        // Android reports negative coordinates for a camera near a rounded
        // corner, especially when the window starts below the status bar.
        box = viewport.intersect(box, {0, 0, surface.width, surface.height})
        if box.w > 0 && box.h > 0 {
            result.cutouts[result.count] = box
            result.count += 1
        }
    }
}
