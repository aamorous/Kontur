// Metadata has no texture ownership. Pages belong to loader.Service or another
// explicit owner; one page can be shared by thousands of sprite handles.
package atlas

import "std:json"
import "std:strings"
import "assets"
import "engine:internal/render"
import "shape"
import "sprite"
import "viewport"

pub struct Page {
    pub file: string
    pub width, height: int
}

pub struct Region {
    pub page, x, y, width, height, scale: int
}

pub struct Catalog {
    pub pages: list[Page]
    source: string
    regions: map[string, Region]
    sources: map[string, Region]
}

pub struct Frame {
    pub texture: render.Texture
    pub uv, pixels: viewport.Rect
    pub page_size, size: vec2
}

struct Record {
    name, source: string
    page, x, y, width, height, scale: int
}

struct Document {
    format, source: string
    version, padding, colors: int
    pages: list[Page]
    regions: list[Record]
}

file fun safe_path(path: &string) -> bool {
    if path == "" || strings.starts(path, "/") || strings.contains(path, "\\") || strings.contains(path, ":") || path.len > 8192 {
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

pub fun decode(data: &string) -> Catalog or string {
    if data.len > 16777216 {
        return fail "atlas: metadata exceeds 16 MiB"
    }
    document: Document
    json.decode(data, *document)?
    if document.version != 1 || document.format != "kontur-atlas-v1" || !safe_path(document.source) {
        return fail "atlas: unsupported format or invalid source"
    }
    if document.pages.len > 4096 || document.regions.len > 4096 || document.padding < 1 || document.padding > 64 || (document.colors != 0 && (document.colors < 2 || document.colors > 256)) {
        return fail "atlas: invalid page/image limits, padding or colors"
    }
    page_names: map[string, bool]
    for page in &document.pages {
        if !safe_path(page.file) || page_names.has(page.file) || page.width < 1 || page.width > 4096 || page.height < 1 || page.height > 4096 || (page.width & (page.width - 1)) != 0 || (page.height & (page.height - 1)) != 0 {
            return fail "atlas: invalid page filename or dimensions"
        }
        page_names[page.file] = true
    }
    result: Catalog = {source: document.source.take(), pages: document.pages.take()}
    result.regions.reserve(document.regions.len)
    result.sources.reserve(document.regions.len)
    for entry in &document.regions {
        if !safe_path(entry.name) || !safe_path(entry.source) || result.regions.has(entry.name) || result.sources.has(entry.source) || entry.page < 0 || entry.page >= result.pages.len {
            return fail "atlas: invalid or duplicate image {entry.name}"
        }
        page := entry.page
        if entry.width < 1 || entry.width > 4096 || entry.height < 1 || entry.height > 4096 || entry.x < document.padding || entry.y < document.padding || entry.width + document.padding > result.pages[page].width - entry.x || entry.height + document.padding > result.pages[page].height - entry.y || (entry.scale != 1 && entry.scale != 2) {
            return fail "atlas: image outside page or invalid scale: {entry.name}"
        }
        value: Region = {entry.page, entry.x, entry.y, entry.width, entry.height, entry.scale}
        result.regions[entry.name] = value
        result.sources[entry.source] = value
    }
    return ok result
}

pub fun load(path: &string = "generated/atlas/atlas.json") -> Catalog or string {
    data := assets.read(path, 16777216)?
    return decode(&data)
}

pub fun count(catalog: &Catalog) -> int {
    return catalog.regions.len
}

pub fun find(catalog: &Catalog, name: &string) -> Region? {
    if found := catalog.regions.get(name) {
        return found
    }
    if found := catalog.sources.get(name) {
        return found
    }
    if name.len > catalog.source.len && name[catalog.source.len] == u8(47) && strings.starts(name, catalog.source) {
        short := &name[catalog.source.len + 1..]
        if found := catalog.regions.get(short) {
            return found
        }
    }
    return none
}

pub fun frame(catalog: &Catalog, textures: &list[render.Texture], name: &string) -> Frame? {
    region := find(catalog, name) or return none
    if region.page >= textures.len || textures[region.page] == {} {
        return none
    }
    width := f32(catalog.pages[region.page].width)
    height := f32(catalog.pages[region.page].height)
    return Frame{texture: textures[region.page], uv: {f32(region.x) / width, f32(region.y) / height, f32(region.width) / width, f32(region.height) / height},
        pixels: {f32(region.x), f32(region.y), f32(region.width), f32(region.height)}, page_size: {width, height}, size: {f32(region.width) / f32(region.scale), f32(region.height) / f32(region.scale)}}
}

pub fun draw(canvas: *shape.Canvas, image: &Frame, area: &viewport.Rect, color: &vec4 = {1, 1, 1, 1}) {
    shape.image(*canvas, image.texture, area, image.uv, color)
}

// The Store borrows the page. Its images cache does not acquire/free that page.
pub fun create(store: *sprite.Store, catalog: &Catalog, textures: &list[render.Texture], name: &string, x: f32 = 0, y: f32 = 0) -> sprite.Handle or string {
    image := frame(catalog, textures, name) or return fail "atlas: image/page is not ready: {name}"
    handle := sprite.create(*store, {texture: image.texture, size: image.page_size}, x, y)?
    store.items[handle].src = image.pixels
    store.items[handle].w = image.size.x
    store.items[handle].h = image.size.y
    return ok handle
}

pub fun set(store: *sprite.Store, handle: &sprite.Handle, catalog: &Catalog, textures: &list[render.Texture], name: &string) -> void or string {
    image := frame(catalog, textures, name) or return fail "atlas: image/page is not ready: {name}"
    sprite.set_image(*store, handle, {texture: image.texture, size: image.page_size})?
    store.items[handle].src = image.pixels
    store.items[handle].w = image.size.x
    store.items[handle].h = image.size.y
    return ok
}
