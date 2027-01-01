package builder

import "std:strings"

@test fun shader_bundle_selection_matches_host_cpu_and_real_tool_capabilities() -> void or string {
    apple := shader_host_platform("macos", "arm64")?
    intel := shader_host_platform("macos", "x64")?
    linux := shader_host_platform("linux", "x64")?
    windows := shader_host_platform("windows", "x64")?
    assert(apple == "macos-arm64" && intel == "macos-x86_64")
    assert(linux == "linux-x86_64" && windows == "windows-x86_64")
    for platform in &list[string] {
        apple, intel
    } {
        names := shader_host_aliases(platform)
        assert(names.len == 5)
        assert(contains_arg(*names, "glslangValidator") && contains_arg(*names, "spirv-cross") && contains_arg(*names, "tint"))
        assert(!contains_arg(*names, "dxc") && !contains_arg(*names, "dxv"))
    }
    for platform in &list[string] {
        linux, windows
    } {
        names := shader_host_aliases(platform)
        assert(names.len == 7 && contains_arg(*names, "dxc") && contains_arg(*names, "dxv"))
    }
    for platform in &list[string] {
        "linux", "windows", "macos", "unknown"
    } {
        switch result_value in shader_host_platform(platform, "unsupported") {
        case ok:
            value := result_value
            assert(false)
        case fail:
            reason := result_value
            assert(strings.contains(&reason, platform))
        }
    }
    return ok
}

@test fun shader_install_verifies_the_exact_tool_set_before_use() -> void or string {
    discover_root()?
    folder := "{root}/.build/shader-install-test-{pid()}"
    mkdir("{folder}/bin")?
    defer {
        _ = remove_tree(&folder)
    }
    for pin in &shader_sources() {
        assert(pin.revision.len == 40 && shader_checksum(pin.sha256))
    }
    for name in &shader_programs() {
        write("{folder}/bin/{name}{suffix()}", name)?
    }
    write("{folder}/SHA256SUMS", shader_receipt(&folder)?)?
    verify_shader_install(&folder)?
    extra := "{folder}/bin/unrelated"
    write(&extra, "untracked")?
    switch verify_shader_install(&folder) {
    case ok:
        panic("unverified program on the shader tool path")
    case fail:
    }
    remove(&extra)?
    write("{folder}/bin/spirv-val{suffix()}", "changed")?
    switch verify_shader_install(&folder) {
    case ok:
        panic("modified tool accepted")
    case fail:
    }
    return ok
}
