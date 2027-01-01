// The catalog is packaged once, then owned explicitly by the application.
package assets

import "std:json"
import "std:strings"
import "std:crypto"
import "std:url"
import "std:glob"

pub const CATALOG = "generated/assets.json"

pub struct Entry {
    pub name, sha256: string
    pub size: int
    pub late: bool
}

pub struct Catalog {
    entries: list[Entry]
    indices: map[string, int]
}

struct Document {
    format: string
    version: int
    entries: list[Entry]
}

fun safe_name(name: &string) -> bool {
    if name == "" || name.len > 8192 || strings.starts(name, "/") || strings.contains(name, "\\") || strings.contains(name, ":") {
        return false
    }
    for part in &strings.split(name, "/") {
        if part == "" || part == "." || part == ".." {
            return false
        }
    }
    for byte in &name {
        if byte < 32 || byte == 127 {
            return false
        }
    }
    return true
}

file fun valid_hash(value: &string) -> bool {
    if value.len != 64 {
        return false
    }
    for byte in &value {
        if !(byte >= '0' && byte <= '9') && !(byte >= 'a' && byte <= 'f') {
            return false
        }
    }
    return true
}

pub fun decode_catalog(data: &string) -> Catalog or string {
    if data.len > 16777216 {
        return fail "assets: catalog exceeds 16 MiB"
    }
    document: Document
    json.decode(data, *document)?
    if document.format != "kontur-assets-v1" || document.version != 1 || document.entries.len > 100000 {
        return fail "assets: unsupported catalog format or entry limit"
    }
    result: Catalog
    result.indices.reserve(document.entries.len)
    for i in 0..document.entries.len {
        entry := &document.entries[i]
        if !safe_name(entry.name) || entry.name == CATALOG || entry.size < 0 || !valid_hash(entry.sha256) || result.indices.has(entry.name) {
            return fail "assets: invalid or duplicate catalog entry {entry.name}"
        }
        result.indices[entry.name] = i
    }
    result.entries = document.entries.take()
    return ok result
}

pub fun load_catalog(path: &string = CATALOG) -> Catalog or string {
    data := read(path, 16777216)?
    return decode_catalog(&data)
}

pub fun count(catalog: &Catalog) -> int {
    return catalog.entries.len
}

pub fun find(catalog: &Catalog, name: &string) -> Entry? {
    if index := catalog.indices.get(name) {
        entry := &catalog.entries[index]
        return Entry{name: entry.name.clone(), sha256: entry.sha256.clone(), size: entry.size, late: entry.late}
    }
    return none
}

file fun matches(pattern, name: &string) -> bool {
    // Catalog lookup historically treats brackets literally and is case-sensitive.
    if strings.count(pattern, "/") >= 128 || strings.count(name, "/") >= 128 {
        return false
    }
    return glob.match(pattern, name, case_sensitive: true, char_classes: false)
}

// Returned names are owned, unchanged paths relative to assets/ on every target.
pub fun names(catalog: &Catalog, pattern: &string = "**") -> list[string] {
    result: list[string]
    for entry in &catalog.entries {
        if matches(pattern, entry.name) {
            result.push(entry.name.clone())
        }
    }
    return result
}

pub fun group(catalog: &Catalog, prefix: &string) -> list[string] {
    result: list[string]
    if !safe_name(prefix) {
        return result
    }
    for entry in &catalog.entries {
        if entry.name == prefix || strings.starts(entry.name, "{prefix}/") {
            result.push(entry.name.clone())
        }
    }
    return result
}

// A group is a top-level resource directory, such as levels or sounds.
pub fun groups(catalog: &Catalog) -> list[string] {
    result: list[string]
    seen: map[string, bool]
    for entry in &catalog.entries {
        parts := strings.split(entry.name, "/")
        if parts.len > 1 && !seen.has(parts[0]) {
            result.push(parts[0].clone())
            seen[parts[0]] = true
        }
    }
    return result
}

file fun escaped_path(name: &string) -> string {
    return url.encode_path(name)
}

pub fun locator(catalog: &Catalog, name: &string, web_base: &string = "assets/") -> string or string {
    index := catalog.indices.get(name) or return fail "assets: resource is absent from catalog: {name}"
    when build.os == "web" {
        if catalog.entries[index].late {
            if web_base == "" || !strings.ends(web_base, "/") {
                return fail "assets: web base must end with /"
            }
            return ok "{web_base}{escaped_path(name)}"
        }
    }
    return ok name.clone()
}

// Verification is explicit: catalog metadata alone does not authenticate a fetch.
pub fun verify(catalog: &Catalog, name, data: &string) -> void or string {
    index := catalog.indices.get(name) or return fail "assets: resource is absent from catalog: {name}"
    entry := &catalog.entries[index]
    if data.len != entry.size || crypto.hex(crypto.sha256(data)) != entry.sha256 {
        return fail "assets: size or SHA256 mismatch: {name}"
    }
    return ok
}

pub fun read_verified(catalog: &Catalog, name: &string, limit: int = 67108864) -> string or string {
    index := catalog.indices.get(name) or return fail "assets: resource is absent from catalog: {name}"
    if limit < 0 || catalog.entries[index].size > limit {
        return fail "assets: resource exceeds read limit: {name}"
    }
    data := read(name, limit)?
    verify(catalog, name, &data)?
    return ok data.take()
}

@test fun catalog_url_escape_preserves_paths_and_encodes_utf8_bytes() {
    assert(escaped_path("a b/#?%ёж.bin") == "a%20b/%23%3F%25%D1%91%D0%B6.bin")
}
