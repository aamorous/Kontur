package system

import "std:build"
import "font"

when build.os == "android" {
    import "std:iter"
    import android "../../../platform/android/jni.h"
    import wnd "../../../platform/window/window.h"
}

struct GlyphTile {
    code: rune
    used: int
    sprite: font.Symbol?
}

struct DeviceGlyphs {
    tiles: list[GlyphTile]
    frame, loaded: int
}

// Opt in only for user-supplied text. Drawing and hit testing reserve
// a stable cell even if the device takes a frame to supply a new symbol.
pub fun use_system_glyphs(f: *font.Face) {
    when build.os == "android" {
        f.fallback = system_glyph
    }
}

const glyph_capacity = 128

fun replacement_tile(tiles: &list[GlyphTile], frame: int) -> int {
    if tiles.len < glyph_capacity {
        return tiles.len
    }
    best := -1
    oldest := frame
    for i in 0..tiles.len {
        if tiles[i].used < oldest {
            best, oldest = i, tiles[i].used
        }
    }
    // Never recycle a texture that is still in the current draw list.
    return best
}

when build.os == "android" {
    fun load_system_glyph(code: rune) -> font.Symbol? {
        side := 48
        pixels := iter.filled(side * side * 4, u8(0))
        result: int
        unsafe {
            result = android.engine_android_glyph(wnd.android_get_native_activity(), i32(code), i32(side),
                addr(pixels[0]), i32(pixels.len))
        }
        if result == 0 {
            return none
        }
        tile := texture(side, side, &pixels) or return none
        return font.Symbol{texture: tile, colored: result == 2}
    }

    fun cached_glyph(cache: *DeviceGlyphs, frame: int, code: rune) -> font.Symbol? {
        for item in *cache.tiles {
            if item.code == code {
                item.used = frame
                return item.sprite
            }
        }
        slot := replacement_tile(cache.tiles, frame)
        if slot < 0 {
            return none
        }
        if frame != cache.frame {
            cache.frame, cache.loaded = frame, 0
        }
        // Bound the UI cost even when pasting hundreds of unfamiliar symbols.
        if cache.loaded >= 6 {
            request_frame()
            return none
        }
        cache.loaded += 1
        entry := GlyphTile{code: code, used: frame, sprite: load_system_glyph(code)}
        if slot == cache.tiles.len {
            cache.tiles.push(entry)
        } else {
            if old := cache.tiles[slot].sprite {
                _ = texture_free(old.texture)
            }
            cache.tiles[slot] = entry
        }
        return cache.tiles[slot].sprite
    }

    fun system_glyph(code: rune) -> font.Symbol? {
        if current == {} {
            return none
        }
        unsafe {
            return cached_glyph(*current[0].device_glyphs, current[0].frames, code)
        }
    }
}
