// Index headers on demand. A cursor points into the immutable compiler image.
// No file body or pointer into a temporary compiler arena survives a request.
@safe extern fun kc_archive_next(cursor: int) -> int

@safe extern fun kc_archive_name(cursor: int) -> int

@safe extern fun kc_archive_read(cursor: int) -> int

archive_index: map[string, int]
archive_cursor: int
archive_engine: bool
archive_ended: bool
archive_packages: string

fun archive_scan(wanted: &string, engine: bool) {
    for !archive_ended && (engine || !archive_engine) {
        next := kc_archive_next(archive_cursor)
        if next == 0 {
            archive_ended = true
            break
        }
        archive_cursor = next
        name := tr_text(kc_archive_name(next))
        if archive_index.has(&name) {
            continue
        }
        if sh_starts(&name, "engine/") {
            archive_engine = true
        } else if sh_starts(&name, "std/") && path_suffix(&name, ".k") {
            archive_packages.push(", ")
            archive_packages.push(name[4..name.len - 2])
        }
        found := name == wanted
        archive_index[name] = next
        if found {
            break
        }
    }
}

export fun kc_bundled_file(raw: int) -> int {
    name := tr_text(raw)
    if !archive_index.has(&name) {
        archive_scan(&name, sh_starts(&name, "engine/"))
    }
    if header := archive_index.get(&name) {
        return kc_archive_read(header)
    }
    return 0
}

export fun kc_standard_names() -> int {
    archive_scan("", false)
    return tc_native_text("fmt, temp, thread, task, build, json, embed{archive_packages}")
}
