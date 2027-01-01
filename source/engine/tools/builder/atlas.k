package builder

import "std:strings"
import "std:os"
import "std:json"
import "std:crypto"
import "std:sort"
import "std:temp"
import "../../src/internal/palette"
import kba "./atlas/native.h"
import native "./host/native.h"

struct AtlasConfig {
    enabled: bool
    source, output: string
    max_size, padding, colors: int
}

struct AtlasSource {
    name, source, encoded: string
    scale, width, height, page, x, y: int
    pixels: list[u8]
}

struct AtlasRect {
    x, y, w, h: int
}

struct AtlasPackingPage {
    free: list[AtlasRect]
    used_w, used_h: int
}

struct AtlasPageRecord {
    file: string
    width, height: int
}

struct AtlasRegionRecord {
    name, source: string
    page, x, y, width, height, scale: int
}

struct AtlasDocument {
    format, source: string
    version, padding, colors: int
    pages: list[AtlasPageRecord]
    regions: list[AtlasRegionRecord]
}

struct AtlasCacheFile {
    name, sha256: string
}

struct AtlasCache {
    key: string
    files: list[AtlasCacheFile]
}

struct AtlasFingerprint {
    name, source, sha256: string
    scale: int
}

file fun atlas_path_ok(path: &string) -> bool {
    if path == "" || path.len > 4096 || strings.starts(path, "/") || strings.contains(path, "\\") || strings.contains(path, ":") {
        return false
    }
    for part in &strings.split(path, "/") {
        if part == "" || part == "." || part == ".." {
            return false
        }
    }
    for byte in &path {
        if byte < 32 {
            return false
        }
    }
    return true
}

file fun atlas_text(values: *map[string, Value], key, fallback: &string) -> string or string {
    if !values.has(key) {
        return ok fallback.clone()
    }
    if values[key].atom.kind != AtomKind.Text {
        return fail "{key}: expected text"
    }
    return ok values[key].atom.text.clone()
}

file fun atlas_integer(values: *map[string, Value], key: &string, fallback: int) -> int or string {
    if !values.has(key) {
        return ok fallback
    }
    if values[key].atom.kind != AtomKind.Integer {
        return fail "{key}: expected an integer"
    }
    return ok values[key].atom.integer
}

fun atlas_parse(values: *map[string, Value]) -> AtlasConfig or string {
    config: AtlasConfig = {source: "images", output: "generated/atlas", max_size: 1024, padding: 2}
    if values.has("assets.atlas.enabled") {
        if values["assets.atlas.enabled"].atom.kind != AtomKind.Boolean {
            return fail "assets.atlas.enabled: expected bool"
        }
        config.enabled = values["assets.atlas.enabled"].atom.boolean
    }
    config.source = atlas_text(*values, "assets.atlas.source", config.source)?
    config.output = atlas_text(*values, "assets.atlas.output", config.output)?
    config.max_size = atlas_integer(*values, "assets.atlas.max_size", config.max_size)?
    config.padding = atlas_integer(*values, "assets.atlas.padding", config.padding)?
    config.colors = atlas_integer(*values, "assets.atlas.colors", 0)?
    atlas_validate(&config)?
    return ok config
}

file fun atlas_validate(config: &AtlasConfig) -> void or string {
    if !atlas_path_ok(config.source) || !atlas_path_ok(config.output) {
        return fail "assets.atlas: source/output must be safe relative directories"
    }
    if config.max_size < 16 || config.max_size > 4096 || (config.max_size & (config.max_size - 1)) != 0 {
        return fail "assets.atlas.max_size: power of two from 16 to 4096"
    }
    if config.padding < 1 || config.padding > 64 || config.padding * 2 >= config.max_size {
        return fail "assets.atlas.padding: 1..64 and smaller than half a page"
    }
    if config.colors != 0 && (config.colors < 2 || config.colors > 256) {
        return fail "assets.atlas.colors: 0 (lossless) or 2..256"
    }
    return ok
}

file fun atlas_image_file(path: &string) -> bool {
    extension := strings.to_lower(os.path_ext(path))
    return extension == ".png" || extension == ".jpg" || extension == ".jpeg" || extension == ".bmp" || extension == ".tga"
}

file fun atlas_source_name(path: &string) -> string, int {
    marker := strings.last_index(path, "@2x.") or -1
    if marker >= 0 && !strings.contains(path[marker + 4..], "/") {
        return "{path[0..marker]}{path[marker + 3..]}", 2
    }
    return path.clone(), 1
}

file fun atlas_sources(config: &AtlasConfig, source_root: &string) -> list[AtlasSource] or string {
    base := "{source_root}/{config.source}"
    if kind(&base) != 2 {
        return fail "atlas source directory does not exist: {base}"
    }
    canonical := real(source_root)
    full_source := real(&base)
    if !strings.starts(&full_source, "{canonical}/") {
        return fail "atlas source escapes assets/: {base}"
    }
    paths: list[string]
    walk(&base, *paths)?
    sort_strings(*paths)
    result: list[AtlasSource]
    by_name: map[string, int]
    encoded_bytes := 0
    for path in &paths {
        if !atlas_image_file(path) {
            continue
        }
        if !strings.starts(real(path), "{canonical}/") {
            return fail "atlas image escapes assets/: {path}"
        }
        relative := path[base.len + 1..]
        if !atlas_path_ok(relative) || config.source.len + relative.len + 1 > 8192 {
            return fail "atlas image has a nonportable logical path: {relative}"
        }
        name, scale := atlas_source_name(relative)
        if previous := by_name.get(name) {
            if result[previous].scale >= scale {
                continue
            }
            encoded_bytes -= result[previous].encoded.len
            if file_size(path) > 67108864 {
                return fail "atlas encoded image exceeds 64 MiB: {path}"
            }
            data := read(path)?
            encoded_bytes += data.len
            if encoded_bytes > 536870912 {
                return fail "atlas encoded inputs exceed 512 MiB"
            }
            result[previous] = {name: name, source: "{config.source}/{relative}", encoded: data.take(), scale: scale}
        } else {
            if result.len == 4096 {
                return fail "atlas supports at most 4096 images"
            }
            if file_size(path) > 67108864 {
                return fail "atlas encoded image exceeds 64 MiB: {path}"
            }
            data := read(path)?
            encoded_bytes += data.len
            if encoded_bytes > 536870912 {
                return fail "atlas encoded inputs exceed 512 MiB"
            }
            by_name[name] = result.len
            result.push({name: name, source: "{config.source}/{relative}", encoded: data.take(), scale: scale})
        }
    }
    return ok result
}

file fun atlas_source_less(a, b: &AtlasSource) -> bool {
    a_side := max(a.width, a.height)
    b_side := max(b.width, b.height)
    if a_side != b_side {
        return a_side > b_side
    }
    area_a := a.width * a.height
    area_b := b.width * b.height
    if area_a != area_b {
        return area_a > area_b
    }
    if a.height != b.height {
        return a.height > b.height
    }
    return a.name < b.name
}

file fun atlas_region_less(a, b: &AtlasRegionRecord) -> bool {
    return a.name < b.name
}

file fun atlas_inside(a, b: &AtlasRect) -> bool {
    return a.x >= b.x && a.y >= b.y && a.x + a.w <= b.x + b.w && a.y + a.h <= b.y + b.h
}

file fun atlas_split(page: *AtlasPackingPage, used: &AtlasRect) {
    split: list[AtlasRect]
    for r in &page.free {
        if used.x >= r.x + r.w || used.x + used.w <= r.x || used.y >= r.y + r.h || used.y + used.h <= r.y {
            split.push(r)
            continue
        }
        if used.x > r.x {
            split.push({r.x, r.y, used.x - r.x, r.h})
        }
        if used.x + used.w < r.x + r.w {
            split.push({used.x + used.w, r.y, r.x + r.w - used.x - used.w, r.h})
        }
        if used.y > r.y {
            split.push({r.x, r.y, r.w, used.y - r.y})
        }
        if used.y + used.h < r.y + r.h {
            split.push({r.x, used.y + used.h, r.w, r.y + r.h - used.y - used.h})
        }
    }
    pruned: list[AtlasRect]
    for i in 0..split.len {
        contained := false
        for j in 0..split.len {
            if i != j && atlas_inside(split[i], split[j]) && (!atlas_inside(split[j], split[i]) || j < i) {
                contained = true
                break
            }
        }
        if !contained {
            pruned.push(split[i])
        }
    }
    page.free = pruned.take()
    page.used_w = max(page.used_w, used.x + used.w)
    page.used_h = max(page.used_h, used.y + used.h)
}

file fun atlas_fit(pages: &list[AtlasPackingPage], width, height: int) -> int, int, int {
    best_page := -1
    best_x, best_y: int
    short := 9223372036854775807
    long := short
    for p in 0..pages.len {
        for r in &pages[p].free {
            if width > r.w || height > r.h {
                continue
            }
            small := min(r.w - width, r.h - height)
            large := max(r.w - width, r.h - height)
            if small < short || (small == short && large < long) || (small == short && large == long && (best_page < 0 || p < best_page || (p == best_page && (r.y < best_y || (r.y == best_y && r.x < best_x))))) {
                best_page = p
                best_x = r.x
                best_y = r.y
                short = small
                long = large
            }
        }
    }
    return best_page, best_x, best_y
}

file fun atlas_power(value: int) -> int {
    result := 1
    for result < value {
        result *= 2
    }
    return result
}

file fun atlas_key(config: &AtlasConfig, images: &list[AtlasSource]) -> string or string {
    signatures: list[AtlasFingerprint]
    for image in &images {
        signatures.push({ (image.name).clone(), (image.source).clone(), crypto.hex(crypto.sha256(image.encoded)), image.scale})
    }
    dependencies := ("kontur-atlas-maxrects-v1").clone()
    dependencies.push(digest(executable)?)
    for file in &list[string] {
        "tools/builder/atlas.k", "tools/builder/atlas/native.c", "tools/builder/atlas/native.h", "vendor/stb/stb_image.h", "vendor/stb/stb_image_write.h"
    } {
        dependencies.push(digest(engine_file(file))?)
    }
    return ok crypto.hex(crypto.sha256("{dependencies}{json.encode(config)}{json.encode(signatures)}"))
}

file fun atlas_cache_name(name: &string) -> bool {
    if name == "atlas.json" {
        return true
    }
    if !strings.starts(name, "page-") || !strings.ends(name, ".png") {
        return false
    }
    middle := name[5..name.len - 4]
    if middle == "" {
        return false
    }
    for c in &middle {
        if c < '0' || c > '9' {
            return false
        }
    }
    return true
}

file fun atlas_cached(folder, key: &string) -> bool {
    text := read("{folder}/record.json") or return false
    record: AtlasCache
    json.decode(text, *record) or return false
    if record.key != key || record.files.len == 0 || record.files.len > 4097 {
        return false
    }
    names: map[string, bool]
    for item in &record.files {
        if names.has(item.name) {
            return false
        }
        names[item.name] = true
        if !atlas_cache_name(item.name) {
            return false
        }
        actual := digest("{folder}/{item.name}") or return false
        if actual != item.sha256 {
            return false
        }
    }
    if !names.has("atlas.json") {
        return false
    }
    document: AtlasDocument
    metadata := read("{folder}/atlas.json") or return false
    json.decode(metadata, *document) or return false
    if document.version != 1 || document.format != "kontur-atlas-v1" || record.files.len != document.pages.len + 1 {
        return false
    }
    for page in &document.pages {
        if !names.has(os.path_base(page.file)) {
            return false
        }
    }
    return true
}

file fun atlas_write_png(page: *list[u8], width, height: int, path: &string) -> void or string {
    if page.len != width * height * 4 {
        return fail "invalid atlas byte count"
    }
    unsafe {
        size: i64
        bytes := kba.png(addr(page[0]), width, height, addr(size))
        if bytes == {} {
            return fail "atlas PNG: {string(kba.message())}"
        }
        defer kba.bytes_free(bytes)
        pending := "{path}.{pid()}.next"
        defer {
            _ = remove(&pending)
        }
        if native.kb_write(temp.cstr(pending), bytes, size) != 0 {
            return fail native_error(path)
        }
        return rename(&pending, path)
    }

    return ok
}

file fun atlas_bake(config: &AtlasConfig, images: *list[AtlasSource], folder, key: &string) -> void or string {
    decoded_bytes := 0
    unsafe {
        for image in *images {
            width, height: i32
            decoded := kba.decode(ptr[void](image.encoded), image.encoded.len, 67108864, addr(width), addr(height))
            if decoded == {} {
                return fail "atlas {image.source}: {string(kba.message())}"
            }
            defer kba.bytes_free(decoded)
            image.width = int(width)
            image.height = int(height)
            decoded_bytes += image.width * image.height * 4
            if decoded_bytes > 536870912 {
                return fail "atlas decoded inputs exceed 512 MiB"
            }
            if image.width + config.padding * 2 > config.max_size || image.height + config.padding * 2 > config.max_size {
                return fail "atlas {image.source}: {image.width}x{image.height} plus padding exceeds {config.max_size}"
            }
            size := image.width * image.height * 4
            image.pixels.reserve(size)
            for i in 0..size {
                image.pixels.push(decoded[i])
            }
        }
    }
    sort.by(*images, atlas_source_less)
    pages: list[AtlasPackingPage]
    for image in *images {
        width := image.width + config.padding * 2
        height := image.height + config.padding * 2
        p, x, y := atlas_fit(&pages, width, height)
        if p < 0 {
            p = pages.len
            pages.push({free: {{0, 0, config.max_size, config.max_size}}})
            x = 0
            y = 0
        }
        atlas_split(*pages[p], {x, y, width, height})
        image.page = p
        image.x = x + config.padding
        image.y = y + config.padding
    }
    document: AtlasDocument = {format: "kontur-atlas-v1", source: (config.source).clone(), version: 1, padding: config.padding, colors: config.colors}
    for image in &images {
        document.regions.push({ (image.name).clone(), (image.source).clone(), image.page, image.x, image.y, image.width, image.height, image.scale})
    }
    sort.by(*document.regions, atlas_region_less)
    record: AtlasCache = {key: (key).clone()}
    mkdir(folder)?
    for p in 0..pages.len {
        width := atlas_power(pages[p].used_w)
        height := atlas_power(pages[p].used_h)
        if width < 1 || height < 1 || width > 4096 || height > 4096 {
            return fail "atlas page must be 1..4096 pixels"
        }
        page: list[u8]
        page.reserve(width * height * 4)
        for i in 0..(width * height * 4) {
            page.push(0)
        }
        for image in &images {
            if image.page == p {
                palette.blit(*page, width, height, image.pixels, image.width, image.height, image.x, image.y, config.padding)?
            }
        }
        palette.quantize(*page, config.colors)?
        name := "page-{p}.png"
        path := "{folder}/{name}"
        atlas_write_png(*page, width, height, &path)?
        document.pages.push({"{config.output}/{name}", width, height})
        record.files.push({name, digest(&path)?})
    }
    metadata := json.encode(document)
    if metadata.len > 16777216 {
        return fail "atlas metadata exceeds 16 MiB"
    }
    atomic_write("{folder}/atlas.json", &metadata)?
    record.files.push({"atlas.json", digest("{folder}/atlas.json")?})
    return atomic_write("{folder}/record.json", json.encode(record))
}

// Resolve the existing ancestor before mkdir: an output root reached through a
// symlink must not create even an empty directory inside source assets.
file fun atlas_output_root(path, source: &string) -> string or string {
    current := absolute(path)
    if is_link(&current) {
        return fail "atlas output root must not be a symbolic link: {current}"
    }
    tail: list[string]
    for kind(&current) == 0 && !is_link(&current) {
        tail.push((os.path_base(&current)).clone())
        parent := os.path_dir(&current)
        if parent == current || parent == "" {
            return fail "atlas output has no existing ancestor: {path}"
        }
        current = parent.clone()
    }
    resolved := real(&current)
    if resolved == "" || kind(&current) != 2 {
        return fail "atlas output ancestor is not a directory: {current}"
    }
    for i in 0..tail.len {
        resolved.push("/{tail[tail.len - 1 - i]}")
    }
    if resolved == source || strings.starts(&resolved, "{source}/") {
        return fail "atlas output resolves inside source assets"
    }
    if os.path_dir(&resolved) == resolved {
        return fail "atlas output must be a dedicated staging directory"
    }
    mkdir(&resolved)?
    destination := real(&resolved)
    if destination == "" || destination == source || strings.starts(&destination, "{source}/") {
        return fail "atlas output resolves inside source assets"
    }
    return ok destination
}

// Descend only through real directories within a canonical root. The first
// pass is read-only, so a rejected publication path cannot modify the cache.
file fun atlas_output_directory(base, relative: &string, create: bool = false) -> string or string {
    current := base.clone()
    for part in &strings.split(relative, "/") {
        current.push("/{part}")
        if is_link(&current) {
            return fail "atlas output contains a symbolic link: {current}"
        }
        actual := kind(&current)
        if actual == 0 && create {
            mkdir(&current)?
            actual = kind(&current)
        }
        if actual != 0 && actual != 2 {
            return fail "atlas output segment is not a directory: {current}"
        }
        if actual == 2 {
            canonical := real(&current)
            if canonical == "" || !strings.starts(&canonical, "{base}/") {
                return fail "atlas output escapes its root: {current}"
            }
            current = canonical.clone()
        }
    }
    return ok current
}

file fun atlas_output_disjoint(path, source: &string) -> void or string {
    if path == source || strings.starts(path, "{source}/") || strings.starts(source, "{path}/") {
        return fail "atlas output/cache overlaps source assets: {path}"
    }
    return ok
}

file fun atlas_owned_files_safe(folder: &string, cache: bool = false) -> void or string {
    if kind(folder) == 0 {
        return ok
    }
    names := list_dir(folder)?
    for name in &names {
        if !atlas_cache_name(name) && !(cache && name == "record.json") {
            continue
        }
        path := "{folder}/{name}"
        if is_link(&path) {
            return fail "atlas output file must not be a symbolic link: {path}"
        }
        if kind(&path) != 1 {
            return fail "atlas output file is not a regular file: {path}"
        }
        canonical := real(&path)
        if canonical == "" || !strings.starts(&canonical, "{folder}/") {
            return fail "atlas output file escapes its directory: {path}"
        }
    }
    return ok
}

// source_root is the project's assets directory; output_root is STAGED assets.
// No input image is edited. Returned names are relative to staged assets/.
fun atlas_build(config: &AtlasConfig, source_root, output_root: &string) -> list[string] or string {
    if !config.enabled {
        return ok {}
    }
    atlas_validate(config)?
    source := real(source_root)
    if source == "" || kind(&source) != 2 {
        return fail "atlas assets directory does not exist: {source_root}"
    }
    destination := atlas_output_root(output_root, &source)?
    target := atlas_output_directory(&destination, config.output)?
    atlas_output_disjoint(&target, &source)?
    atlas_owned_files_safe(&target)?
    images := atlas_sources(config, &source)?
    key := atlas_key(config, &images)?
    cache := atlas_output_directory(os.path_dir(&destination), ".atlas-cache/{key}")?
    atlas_output_disjoint(&cache, &source)?
    atlas_owned_files_safe(&cache, true)?
    if !atlas_cached(&cache, &key) {
        cache = atlas_output_directory(os.path_dir(&destination), ".atlas-cache/{key}", true)?
        atlas_bake(config, *images, &cache, &key)?
    }
    record: AtlasCache
    record_text := read("{cache}/record.json")?
    json.decode(record_text, *record)?
    target = atlas_output_directory(&destination, config.output, true)?
    atlas_owned_files_safe(&target)?
    previous := list_dir(&target)?
    for name in &previous {
        if atlas_cache_name(name) {
            remove("{target}/{name}")?
        }
    }
    result: list[string]
    for item in &record.files {
        copy("{cache}/{item.name}", "{target}/{item.name}")?
        result.push("{config.output}/{item.name}")
    }
    return ok result
}
