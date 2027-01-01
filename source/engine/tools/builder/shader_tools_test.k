package builder

import "std:strings"
import "std:crypto"
import "std:json"
import "std:temp"
import native "./host/native.h"

file fun shader_test_host() -> bool {
    return ((host_os() == "linux" || host_os() == "windows") && host_arch() == "x64") || (host_os() == "macos" && (host_arch() == "arm64" || host_arch() == "x64"))
}

file fun shader_test_info(body: &string) -> ShaderBundle {
    name := "kontur-shaderc{suffix()}"
    platform := shader_host_platform(host_os(), host_arch()) or ""
    info: ShaderBundle = {
        format: host_os() == "linux" ? "kontur-shaderc-bundle-v1" : "kontur-shaderc-bundle-v2",
        platform: platform.clone(), archive: "bundle.xz", glibc_min: "0",
        bytes: 16, sha256: crypto.hex(crypto.sha256("compressed input")),
        aliases: shader_host_aliases(&platform)
    }
    info.files["bin/{name}"] = {sha256: crypto.hex(crypto.sha256(body)), bytes: body.len}
    return info
}

file fun shader_test_cache(info: &ShaderBundle, folder, body: &string) -> void or string {
    name := "kontur-shaderc{suffix()}"
    target := "{folder}/cache/{info.sha256}/bin"
    mkdir(&target)?
    write("{target}/{name}", body)?
    chmod("{target}/{name}")?
    when build.os != "windows" {
        for alias in &info.aliases {
            unsafe {
                if native.kb_link(temp.cstr(name), temp.cstr("{target}/{alias}")) != 0 {
                    return fail native_error("test shader alias")
                }
            }
        }
    }
    return ok
}

file fun shader_test_options(folder: &string) {
    options.target = "shaders"
    options.manifest = "{folder}/bundle.json"
    options.cache = "{folder}/cache"
}

@test fun shader_cache_is_verified_and_reused_without_the_compressed_archive() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-warm-{pid()}"
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    body := "trusted shader fixture\n"
    info := shader_test_info(body)
    shader_test_cache(&info, &folder, body)?
    write("{folder}/bundle.json", json.encode(info))?
    shader_test_options(&folder)
    path := shader_tools()?
    assert(path == "{folder}/cache/{info.sha256}/bin" && kind("{folder}/bundle.xz") == 0)
    // A stale or damaged archive is irrelevant to an already verified cache.
    write("{folder}/bundle.xz", "not an xz stream")?
    assert((shader_tools()?) == path)
    return ok
}

@test fun shader_cache_rejects_same_length_executable_tampering() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-tamper-{pid()}"
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    body := "trusted shader fixture\n"
    info := shader_test_info(body)
    shader_test_cache(&info, &folder, body)?
    write("{folder}/bundle.json", json.encode(info))?
    write("{folder}/cache/{info.sha256}/bin/kontur-shaderc{suffix()}", "corrupt shader fixture\n")?
    shader_test_options(&folder)
    switch result_value in shader_tools() {
    case ok:
        panic("unverified shader cache was accepted")
    case fail:
        reason := result_value
        assert(strings.contains(&reason, "checksum"))
    }
    return ok
}

@test fun shader_cache_repairs_truncated_and_same_size_corrupted_executables() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-repair-{pid()}"
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    mkdir(&folder)?
    body := "trusted shader fixture\n"
    input := "{folder}/input"
    write(&input, body)?
    xz := xz_binary()?
    command: list[string] = {xz, "--compress", "--stdout", input.clone()}
    child := start(*command, "{folder}/bundle.xz", 1024 * 1024)?
    status := wait(child)
    forget(child)
    assert(status == 0)
    info := shader_test_info(body)
    info.sha256 = digest("{folder}/bundle.xz")?
    info.bytes = file_size("{folder}/bundle.xz")
    shader_test_cache(&info, &folder, body)?
    write("{folder}/bundle.json", json.encode(info))?
    shader_test_options(&folder)
    for damaged in &list[string] {
        "cut", "corrupt shader fixture\n"
    } {
        write("{folder}/cache/{info.sha256}/bin/kontur-shaderc{suffix()}", damaged)?
        bin := shader_tools()?
        assert((read("{bin}/kontur-shaderc{suffix()}")?) == body)
    }
    remove("{folder}/bundle.xz")?
    _ = shader_tools()?
    return ok
}

@test fun shader_cache_rejects_manifest_hashes_that_are_not_safe_directory_names() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-hash-{pid()}"
    mkdir(&folder)?
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    info := shader_test_info("trusted shader fixture\n")
    info.sha256 = "{strings.repeat("a", 63)}/"
    write("{folder}/bundle.json", json.encode(info))?
    shader_test_options(&folder)
    switch result_value_1 in shader_tools() {
    case ok:
        panic("invalid shader manifest hash was accepted")
    case fail:
        reason := result_value_1
        assert(strings.contains(&reason, "checksum"))
    }
    return ok
}

@test fun shader_cache_rejects_replaced_command_aliases() -> void or string {
    if !shader_test_host() {
        return ok
    }
    when build.os == "windows" {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-alias-{pid()}"
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    body := "trusted shader fixture\n"
    info := shader_test_info(body)
    shader_test_cache(&info, &folder, body)?
    write("{folder}/bundle.json", json.encode(info))?
    alias := "{folder}/cache/{info.sha256}/bin/glslangValidator"
    remove(&alias)?
    write(&alias, body)?
    shader_test_options(&folder)
    switch result_value_2 in shader_tools() {
    case ok:
        panic("a replaced shader command alias was accepted")
    case fail:
        reason := result_value_2
        assert(strings.contains(&reason, "alias"))
    }
    return ok
}

@test fun shader_cold_cache_rejects_an_archive_before_unpacking_when_its_hash_is_wrong() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/shader-archive-{pid()}"
    mkdir(&folder)?
    saved := options.clone()
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    info := shader_test_info("trusted shader fixture\n")
    info.bytes = 16
    write("{folder}/bundle.json", json.encode(info))?
    write("{folder}/bundle.xz", "corrupt archive!")?
    shader_test_options(&folder)
    switch result_value_3 in shader_tools() {
    case ok:
        panic("an unverified shader archive was accepted")
    case fail:
        reason := result_value_3
        assert(strings.contains(&reason, "checksum"))
    }
    assert(kind("{folder}/cache/{info.sha256}") == 0)
    return ok
}

@test fun tracked_shader_bundle_bootstraps_a_cold_cache_from_the_internal_tools_directory() -> void or string {
    if !shader_test_host() {
        return ok
    }
    discover_root()?
    saved := options.clone()
    folder := "{root}/.build/shader-install-{pid()}"
    defer {
        options = saved
        _ = remove_tree(&folder)
    }
    options.target = "shaders"
    options.manifest = default_manifest()
    options.cache = "{folder}/cache"
    when build.os == "linux" {
        source := read(engine_file("tools/shaders/prebuilt/linux-x86_64.json"))?
        pinned: ShaderBundle
        json.decode(source, *pinned)?
        libc: string
        unsafe {
            libc = string(native.kb_libc()).clone()
        }
        if libc == "" || !version_at_least(&libc, pinned.glibc_min) {
            switch result_value_4 in shader_tools() {
            case ok:
                panic("a shader bundle requiring a newer glibc was accepted")
            case fail:
                reason := result_value_4
                assert(strings.contains(&reason, "require glibc >= {pinned.glibc_min}"))
            }
            assert(kind(options.cache) == 0)
            return ok
        }
    }
    installed := shader_tools()?
    assert(strings.starts(&installed, "{folder}/cache/") && kind("{installed}/kontur-shaderc{suffix()}") == 1)
    commands: list[string] = {"{installed}/kontur-shaderc{suffix()}", "--list"}
    run(*commands)?
    return ok
}
