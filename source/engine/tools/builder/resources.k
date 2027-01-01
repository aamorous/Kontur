package builder

import "std:strings"
import "std:glob"
import "std:build"
import "std:crypto"
import "std:fmt"
import "std:zip"
import "std:os"
import "std:json"
import "std:temp"
import native "./host/native.h"
import kfont "../../src/ui/font/native.h"

fun put_le(out: *string, value: u64, bytes: int) {
    for i in 0..bytes {
        out.push(u8((value >> u32(i * 8)) & 255))
    }
}

fun put_be(out: *string, value: u64, bytes: int) {
    for i in 0..bytes {
        out.push(u8((value >> u32((bytes - i - 1) * 8)) & 255))
    }
}

fun get_le(data: &string, at, bytes: int) -> u64 {
    value: u64
    for i in 0..bytes {
        value |= u64(data[at + i]) << u32(i * 8)
    }
    return value
}

fun png_chunk(out: *string, kind, data: &string) {
    put_be(*out, u64(data.len), 4)
    out.push(kind)
    out.push(data)
    put_be(*out, u64(zip.crc32("{kind}{data}")), 4)
}

fun alpha_png(alpha: &string, width, height: int) -> string {
    header: string
    put_be(*header, u64(width), 4)
    put_be(*header, u64(height), 4)
    for byte in &list[u8] {
        8, 4, 0, 0, 0
    } {header.push(byte)}
    rows: string
    rows.reserve(height * (width * 2 + 1))
    for y in 0..height {
        rows.push(u8(0))
        for x in 0..width {
            rows.push(u8(255))
            rows.push(alpha[y * width + x])
        }
    }
    out: string = "\x89PNG\r\n\x1a\n"
    png_chunk(*out, "IHDR", &header)
    png_chunk(*out, "IDAT", zip.zlib(&rows))
    png_chunk(*out, "IEND", "")
    return (out).clone()
}

fun float9(value: f32) -> string {
    unsafe {
        return string(native.kb_float9(value)).clone()
    }
}

fun fonts() -> void or string {
    folder := "{engine_dir()}/.build/font-bake"
    lock := cache_lock("{folder}/.lock")?
    dependencies: string
    for path in &list[string] {
        "tools/builder/resources.k", "src/ui/font/native.c", "src/ui/font/native.h", "vendor/stb/stb_truetype.h", "vendor/stb/stb_image.h"
    } {
        dependencies.push(digest(engine_file(path))?)
    }
    for name in &list[string] {
        "Inter-Regular", "Inter-Medium", "opengost-type-a", "opengost-type-a-upright"
    } {
        ttf := "{engine_dir()}/assets/fonts/{name}.ttf"
        if kind(&ttf) != 1 {
            continue
        }
        height: f32 = strings.starts(name, "Inter") ? 48 : 64
        png := "{engine_dir()}/assets/font_{strings.to_lower(name)}.png"
        metrics := "{strings.trim_suffix(&png, ".png")}.txt"
        key := crypto.hex(crypto.sha256("{dependencies}{digest(&ttf)?}"))
        cache := "{folder}/{name}.native.sha256"
        previous: string
        if kind(&cache) == 1 {
            previous = read(&cache) or ""
        }
        if kind(&png) == 1 && kind(&metrics) == 1 {
            current := "{key}:{digest(&png)?}:{digest(&metrics)?}"
            if previous == current {
                continue
            }
        }
        data := read(&ttf)?
        unsafe {
            font := kfont.open(ptr[void](data), data.len)
            if font == {} {
                return fail "cannot open {ttf}"
            }
            defer kfont.close(font)
            width := 1024
            atlas_height := 1024
            alpha := strings.repeat("\0", width * atlas_height)
            text: string
            codes: list[int]
            for c in 32..128 {
                codes.push(c)
            }
            for c in 0x400..0x460 {
                codes.push(c)
            }
            for c in &"«»—–№°×…’“”±‘„←→·≈Ø²³¹⁰⁴⁵⁶⁷⁸⁹⁻φ↔−√τΩμ∞ø≤≥≠" {
                codes.push(int(c))
            }
            // Append the extra runtime alphabet after the original rows. Older
            // readers still see the same prefix of ASCII and drafting glyphs.
            for code in 0x2500..0x2600 {
                codes.push(code)
            }
            for code in &"αβ₂₄⌀\xc2\xa0µÉé÷•‹›⏎�↑↓Δπν‑↻" {
                codes.push(int(code))
            }
            x, y, row_height := 1, 1, 0
            for code in &codes {
                if !kfont.has(font, code) {
                    text.push("0 0 0 0 0 0 0\n")
                    continue
                }
                glyph: kfont.glyph
                pixels := kfont.glyph_sdf(font, code, height, addr(glyph))
                defer kfont.release(pixels)
                w, h := int(glyph.width), int(glyph.height)
                if x + w + 1 > width {
                    x = 1
                    y += row_height + 1
                    row_height = 0
                }
                if w < 0 || h < 0 || w + 2 > width || y + h + 1 > 4096 || (w * h > 0 && pixels == {}) {
                    return fail "{ttf}: glyph {code} does not fit"
                }
                for y + h + 1 > atlas_height {
                    alpha.push(strings.repeat("\0", width * atlas_height))
                    atlas_height *= 2
                }
                output := ptr[u8](alpha)
                for yy in 0..h {
                    for xx in 0..w {
                        output[(y + yy) * width + x + xx] = pixels[yy * w + xx]
                    }
                }
                text.push("{x} {y} {x + w} {y + h} {glyph.x} {glyph.y} {float9(glyph.advance)}\n")
                x += w + 1
                row_height = max(row_height, h)
            }
            atomic_write(&png, alpha_png(&alpha, width, atlas_height))?
            header := "font {int(height)} {float9(kfont.ascent(font, height))} {float9(kfont.line_height(font, height))} {width} {atlas_height} sdf extras extended technical\n"
            atomic_write(&metrics, "{header}{text}")?
        }
        atomic_write(&cache, "{key}:{digest(&png)?}:{digest(&metrics)?}")?
        warn("Baked assets/font_{strings.to_lower(name)}.png at {int(height)}px")
    }
    for name in &list[string] {
        "panel_light", "button_light", "panel_dark", "button_dark"
    } {
        source := "{engine_dir()}/assets/images/ui/{name}.png"
        if kind(&source) != 1 {
            continue
        }
        target := "{engine_dir()}/assets/ui_{name}.rgba"
        cache := "{folder}/ui-{name}.native.sha256"
        key := crypto.hex(crypto.sha256("{dependencies}{digest(&source)?}"))
        previous: string
        if kind(&cache) == 1 {
            previous = read(&cache) or ""
        }
        if kind(&target) == 1 {
            current := "{key}:{digest(&target)?}"
            if previous == current {
                continue
            }
        }
        bytes := read(&source)?
        unsafe {
            width, height: i32
            pixels := kfont.rgba_decode(ptr[void](bytes), bytes.len, addr(width), addr(height))
            if pixels == {} {
                return fail "cannot decode {source}"
            }
            defer kfont.release(pixels)
            if width != 16 || height != 16 {
                return fail "{source}: expected 16×16 UI image"
            }
            data: string
            data.reserve(1024)
            for i in 0..1024 {
                data.push(pixels[i])
            }
            atomic_write(&target, &data)?
        }
        atomic_write(&cache, "{key}:{digest(&target)?}")?
    }
    return ok
}

fun glob_segment(pattern, name: &string) -> bool {
    return glob.match_segment(pattern, name, case_sensitive: build.os != "windows", char_classes: true)
}

fun glob_paths(parts: *list[string], at: int, base: &string, matched: *list[string], depth: int = 0) -> void or string {
    if depth > 64 {
        return fail "asset glob is too deep"
    }
    if at == parts.len {
        if kind(base) != 0 {
            matched.push((base).clone())
        }
        return ok
    }
    if kind(base) != 2 {
        return ok
    }
    if parts[at] == "**" {
        glob_paths(*parts, at + 1, base, *matched, depth + 1)?
        if at + 1 == parts.len {
            return ok
        }
        names := list_dir(base)?
        for name in &names {
            child := "{base}/{name}"
            if kind(&child) == 2 && !is_link(&child) {
                glob_paths(*parts, at, &child, *matched, depth + 1)?
            }
        }
        return ok
    }
    names := list_dir(base)?
    for name in &names {
        if glob_segment(parts[at], name) {
            glob_paths(*parts, at + 1, "{base}/{name}", *matched, depth + 1)?
        }
    }
    return ok
}

fun glob_parts(pattern: *list[string], name: *list[string], a, b: int) -> bool {
    if a == pattern.len {
        return b == name.len
    }
    if b == name.len {
        for i in a..pattern.len {
            if pattern[i] != "**" {
                return false
            }
        }
        return true
    }
    return glob.match(strings.join(pattern[a..], "/"), strings.join(name[b..], "/"),
        case_sensitive: build.os != "windows", char_classes: true)
}

fun app_assets_dir() -> string {
    own := "{root}/assets"
    return (kind(&own) == 2 || project_engine == "" ? own : "{engine_dir()}/assets").clone()
}

fun asset_files(data: *Manifest, base: &string = "") -> list[string] or string {
    selected: list[string]
    seen: map[string, bool]
    assets := base == "" ? "{root}/assets" : base
    roots: list[string] = {assets.clone()}
    if base == "" && project_engine != "" {
        roots.push("{engine_dir()}/assets")
    }
    if base == "" && prepared != "" {
        roots.push("{prepared}/assets")
    }
    for pattern in &data.assets {
        raw := strings.replace(pattern, "\\", "/")
        normalized := normalize(&raw)
        parts: list[string]
        if normalized != "" {
            parts = strings.split(&normalized, "/")
        }
        matched := false
        for directory in &roots {
            canonical := real(directory)
            entries, files: list[string]
            glob_paths(*parts, 0, directory, *entries)?
            for entry in &entries {
                if strings.ends(&raw, "/") && kind(entry) != 2 {
                    continue
                }
                walk(entry, *files)?
            }
            for full in &files {
                relative := full[directory.len + 1..full.len]
                resolved := real(full)
                if !strings.starts(&resolved, "{canonical}/") {
                    return fail "asset escapes assets/: {relative}"
                }
                matched = true
                if !seen.has(relative) {
                    selected.push((relative).clone())
                    seen[relative] = true
                }
            }
        }
        if !matched {
            return fail "asset pattern matched no files: {pattern}"
        }
    }
    sort_strings(*selected)
    return ok selected
}

fun print_assets(values: &list[string]) {
    fmt.println(json.encode(values))
}

fun stage_assets(selected: *list[string], out: &string) -> void or string {
    destination := real(out)
    source := real(root)
    assets := real(app_assets_dir())
    prefix := strings.ends(&destination, "/") ? destination : "{destination}/"
    if destination == "" || source == "" || assets == "" || destination == source || strings.starts(&source, prefix) || destination == assets || strings.starts(&destination, "{assets}/") {
        return fail "output directory overlaps project sources: {out}"
    }
    remove_tree("{out}/assets")?
    mkdir("{out}/assets")?
    for relative in &selected {
        copy(source_path("assets/{relative}"), "{out}/assets/{relative}")?
    }
    return ok
}
