package builder

import "std:os"

@test fun engine_source_archive_round_trip() -> void or string {
    discover_root()?
    path := "{root}/.build/extract-{pid()}"
    defer {
        _ = remove_tree(&path)
    }
    source: string = "//@file engine/project.manifest\n[game]\n//@end\n"
    source.push("//@file engine/src/test.k\npackage test\n//@end\n")
    source.push("//@file engine/assets/shaders/simple.k\n@fragment fun paint(color: vec4) -> vec4 = color\n//@end\n")
    source.push("//@file engine/assets/data.base64\nYQBi\n//@end\n")
    unpack_engine(&source, &path)?
    assert((read("{path}/src/test.k")?) == "package test\n")
    assert((read("{path}/assets/data")?) == "a\0b")
    assert((read("{path}/assets/shaders/simple.k")?) == "@fragment fun paint(color: vec4) -> vec4 = color\n")
    switch reason in unpack_engine(&source, &path) {
    case ok:
        return fail "overwrote an existing SDK"
    case fail:
        assert(reason != "")
    }
    write("{path}/src/test.k", "package fake\n")?
    remove("{path}/assets/data")?
    cached_engine(&source, &path)?
    assert((read("{path}/src/test.k")?) == "package test\n")
    assert((read("{path}/assets/data")?) == "a\0b")
    write("{path}/src/test.k", "package fake\n")?
    cached_engine(&source, &path)?
    assert((read("{path}/src/test.k")?) == "package test\n")
    write("{path}/.generated", "keep")?
    cached_engine(&source, &path)?
    assert((read("{path}/.generated")?) == "keep")
    remove_tree(&path)?
    remove("{path}.lock")?
    switch reason in unpack_engine(source[..source.len - 2], &path) {
    case ok:
        return fail "accepted a truncated archive"
    case fail:
        assert(reason != "" && !os.exists(&path))
    }
    return ok
}
