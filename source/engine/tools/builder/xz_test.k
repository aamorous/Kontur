package builder

import "std:json"
import "std:strings"
import "std:os"

@test fun bundled_xz_precedes_a_broken_xz_even_if_already_later_in_path() -> void or string {
    discover_root()?
    saved := clean_environment({"KONTUR_XZ", "PATH"})?
    defer {
        _ = restore_environment(&saved)
    }
    binary := xz_binary()?
    folder := os.path_dir(&binary)
    separator := host_os() == "windows" ? ";" : ":"
    set_env("PATH", "{root}/broken-tools{separator}{folder}")?
    setup_archive_tools()?
    assert(strings.starts(env("PATH"), "{folder}{separator}"))
    return ok
}

@test fun bundled_xz_runs_without_an_installed_xz() -> void or string {
    discover_root()?
    saved := clean_environment({"KONTUR_XZ"})?
    defer {
        _ = restore_environment(&saved)
    }
    binary := xz_binary()?
    assert(strings.starts(&binary, engine_file("tools/xz/prebuilt/")))
    log := "{root}/.build/xz-version-{pid()}.log"
    mkdir(os.path_dir(&log))?
    defer {
        _ = remove(&log)
    }
    args: list[string] = {binary, "--version"}
    output := capture(*args, &log)?
    assert(strings.contains(&output, "5.8.4"))
    return ok
}

@test fun xz_metadata_rejects_path_escape_truncation_and_same_size_corruption() -> void or string {
    discover_root()?
    saved := clean_environment({"KONTUR_XZ"})?
    defer {
        _ = restore_environment(&saved)
    }
    platform := host_os()
    arch := host_arch()
    name := "{platform}-{arch}"
    text := read(engine_file("tools/xz/prebuilt/{name}.json"))?
    info: XzPackage
    json.decode(text, *info)?
    data := read(engine_file("tools/xz/prebuilt/{info.executable}"))?
    actual := root.clone()
    folder := "{root}/.build/xz-manifest-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    root = folder.clone()
    defer {
        root = actual
    }
    base := "{folder}/tools/xz/prebuilt"
    path := "{base}/{info.executable}"
    manifest := "{base}/{name}.json"
    mkdir(os.path_dir(&path))?
    assert(engine_file("tools/xz/prebuilt") == base)
    write(&path, &data)?
    write(&manifest, json.encode(info))?
    good := xz_binary()?
    assert(good == path)
    info.executable = "../xz"
    write(&manifest, json.encode(info))?
    switch result_value in xz_binary() {
    case ok:
        value := result_value
        assert(false)
    case fail:
        {}
    }
    json.decode(text, *info)?
    write(&manifest, json.encode(info))?
    write(&path, "truncated")?
    switch result_value_1 in xz_binary() {
    case ok:
        value := result_value_1
        assert(false)
    case fail:
        {}
    }
    write(&path, strings.repeat("!", data.len))?
    switch result_value_2 in xz_binary() {
    case ok:
        value := result_value_2
        assert(false)
    case fail:
        {}
    }
    return ok
}
