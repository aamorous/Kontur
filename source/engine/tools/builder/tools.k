package builder

import "std:strings"
import "std:json"
import "std:os"
import "std:fmt"
import "std:temp"
import native "./host/native.h"

struct ToolFile {
    sha256: string
    bytes: int
}

struct ShaderBundle {
    format, platform, archive, sha256, glibc_min: string
    bytes: int
    files: map[string, ToolFile]
    aliases: list[string]
}

fun shader_checksum(value: &string) -> bool {
    if value.len != 64 {
        return false
    }
    for i in 0..value.len {
        if !((value[i] >= '0' && value[i] <= '9') || (value[i] >= 'a' && value[i] <= 'f')) {
            return false
        }
    }
    return true
}

fun shader_host_platform(platform, arch: &string) -> string or string {
    if platform == "macos" && (arch == "arm64" || arch == "x64") {
        return ok arch == "arm64" ? "macos-arm64" : "macos-x86_64"
    }
    if (platform == "linux" || platform == "windows") && arch == "x64" {
        return ok "{platform}-x86_64"
    }
    return fail "no bundled shader tools for {platform}/{arch}; install native shader tools from their SDKs"
}

fun shader_host_aliases(platform: &string) -> list[string] {
    aliases: list[string] = {"glslangValidator", "spirv-opt", "spirv-val", "spirv-cross", "tint"}
    if !strings.starts(platform, "macos-") {
        aliases.push("dxc")
        aliases.push("dxv")
    }
    return aliases
}

fun version_at_least(current, required: &string) -> bool {
    a := strings.split(current, ".")
    b := strings.split(required, ".")
    for i in 0..max(a.len, b.len) {
        av, bv := 0, 0
        if i < a.len {
            av = strings.parse_int(a[i]) or 0
        }
        if i < b.len {
            bv = strings.parse_int(b[i]) or 0
        }
        if av != bv {
            return av > bv
        }
    }
    return true
}

fun verify_shader_cache(info: *ShaderBundle, folder: &string) -> void or string {
    name := "kontur-shaderc{suffix()}"
    spec := (info.files["bin/{name}"]).clone()
    binary := "{folder}/bin/{name}"
    if kind(&binary) != 1 || is_link(&binary) || file_size(&binary) != spec.bytes {
        return fail "invalid cached shader executable: {binary}"
    }
    sha := digest(&binary)?
    if sha != spec.sha256 {
        return fail "shader executable checksum mismatch"
    }
    if host_os() == "windows" {
        return ok
    }
    for alias in &info.aliases {
        path := "{folder}/bin/{alias}"
        if !is_link(&path) || real(&path) != real(&binary) {
            return fail "invalid shader tool alias: {alias}"
        }
    }
    return ok
}

fun shader_tools() -> string or string {
    platform := shader_host_platform(host_os(), host_arch())?
    manifest := engine_file("tools/shaders/prebuilt/{platform}.json")
    if options.target == "shaders" && options.manifest != default_manifest() {
        manifest = (options.manifest).clone()
    }
    info: ShaderBundle
    source := read(&manifest)?
    json.decode(source, *info)?
    name := "kontur-shaderc{suffix()}"
    format := host_os() == "linux" ? "kontur-shaderc-bundle-v1" : "kontur-shaderc-bundle-v2"
    if info.format != format || info.platform != platform || info.files.len != 1 || !info.files.has("bin/{name}") || info.archive == "" || os.path_base(info.archive) != info.archive {
        return fail "invalid single-executable shader manifest"
    }
    required := shader_host_aliases(&platform)
    if info.aliases.len != required.len {
        return fail "invalid shader aliases"
    }
    for alias in &required {
        if !contains_arg(*info.aliases, alias) {
            return fail "missing shader alias {alias}"
        }
    }
    if host_os() == "linux" {
        libc: string
        unsafe {
            libc = string(native.kb_libc()).clone()
        }
        if libc == "" || !version_at_least(&libc, info.glibc_min) {
            return fail "bundled shader tools require glibc >= {info.glibc_min}; build pinned tools for this host"
        }
    }
    spec := (info.files["bin/{name}"]).clone()
    if spec.bytes < 1 || spec.bytes > 512 * 1024 * 1024 || info.bytes < 1 || !shader_checksum(info.sha256) || !shader_checksum(spec.sha256) {
        return fail "invalid shader sizes/checksum"
    }
    cache := options.cache == "" ? "{cache_home()}/shader-tools/prebuilt" : options.cache
    folder := "{cache}/{info.sha256}"
    lease := cache_lock("{folder}.lock")?
    cache_error: string
    // A verified cache is self-contained. The compressed archive is only
    // needed to install a cold cache, not to reuse an existing installation.
    if kind(&folder) == 2 {
        switch reason in verify_shader_cache(*info, &folder) {
        case ok:
            return ok "{folder}/bin"
        case fail:
            cache_error = reason
        }
    }
    archive := "{os.path_dir(&manifest)}/{info.archive}"
    if kind(&archive) != 1 && (options.target != "shaders" || options.manifest == default_manifest()) {
        archive = engine_file("tools/shaders/prebuilt/{info.archive}")
    }
    if kind(&archive) == 0 && cache_error == "" {
        if builder_english() {
            return fail "no packaged shader compiler for {platform}. Run kontur setup shaders, install the tools on PATH or set KONTUR_SHADERC"
        }
        return fail "в этой сборке нет компилятора шейдеров для {platform}. Запустите kontur setup shaders, добавьте утилиты в PATH или задайте KONTUR_SHADERC"
    }
    if file_size(&archive) != info.bytes {
        if cache_error != "" {
            return fail "{cache_error}; shader archive size mismatch"
        }
        return fail "shader archive size mismatch"
    }
    sha := digest(&archive)?
    if sha != info.sha256 {
        return fail "shader archive checksum mismatch"
    }
    {
        pending := "{cache}/.unpack-{pid()}"
        if kind(&pending) != 0 {
            remove_tree(&pending)?
        }
        mkdir("{pending}/bin")?
        defer {
            _ = remove_tree(&pending)
        }
        xz := xz_binary()?
        args: list[string] = {xz, "--decompress", "--stdout", archive}
        child := start(*args, "{pending}/bin/{name}", spec.bytes)?
        status := wait(child)
        forget(child)
        if status != 0 {
            return fail "shader executable unpack failed: xz exit {status}"
        }
        chmod("{pending}/bin/{name}")?
        if host_os() != "windows" {
            for alias in &info.aliases {
                unsafe {
                    if native.kb_link(temp.cstr(name), temp.cstr("{pending}/bin/{alias}")) != 0 {
                        return fail native_error("shader alias")
                    }
                }
            }
        }
        verify_shader_cache(*info, &pending)?
        if kind(&folder) != 0 {
            remove_tree(&folder)?
        }
        switch reason in rename(&pending, &folder) {
        case ok:
            {}
        case fail:
            if kind(&folder) != 2 {
                return fail reason
            }
        }
    }
    verify_shader_cache(*info, &folder)?
    return ok "{folder}/bin"
}

// A standalone main.k can embed kernels without running a project command.
// Do not change the compiler's environment or the active project.
pub fun installed_shaderc() -> string or string {
    // A source installation provides individual tools, not a dispatcher.
    installed := shader_install_path()
    if kind(&installed) == 2 {
        verify_shader_install(&installed)?
        return ok "{installed}/bin"
    }
    switch shader_host_platform(host_os(), host_arch()) {
    case fail:
        return ok ""
    case ok:
        {}
    }
    previous := project_engine.take()
    defer {
        project_engine = previous.take()
    }
    project_engine = env("KONTUR_ENGINE")
    if project_engine == "" {
        project_engine = installed_engine()?
    }
    folder := shader_tools()?
    return ok "{folder}/kontur-shaderc{suffix()}"
}

fun setup_shaders() -> void or string {
    if env("KONTUR_SHADERC") != "" || which("kontur-shaderc") != "" {
        return ok
    }
    available := which("glslangValidator") != "" && which("spirv-opt") != "" && which("spirv-val") != "" && which("spirv-cross") != ""
    if renderer_has(options.renderer_chain, "webgpu") || options.renderer == "webgpu" {
        available = available && which("tint") != ""
    }
    if (renderer_has(options.renderer_chain, "d3d12") || options.renderer == "d3d12") && !options.d3d12_dxbc {
        available = available && which("dxc") != ""
    }
    if available {
        return ok
    }
    separator := host_os() == "windows" ? ";" : ":"
    installed := shader_install_path()
    if kind(&installed) == 2 {
        verify_shader_install(&installed)?
        return set_env("PATH", "{installed}/bin{separator}{env("PATH")}")
    }
    switch shader_host_platform(host_os(), host_arch()) {
    case fail:
        return ok
    case ok:
        {}
    }
    folder := shader_tools()?
    set_env("KONTUR_SHADERC", "{folder}/kontur-shaderc{suffix()}")?
    return set_env("PATH", "{folder}{separator}{env("PATH")}")
}

fun check_all() -> void or string {
    ensure_compiler()?
    setup_shaders()?
    args: list[string] = {options.compiler.clone(), "test", engine_file("tools/builder"), engine_file("dev/tests"), "--strict-c"}
    language_tests := "{language_dir()}/dev/tests"
    if kind(&language_tests) != 2 {
        language_tests = "{language_dir()}/tests"
    }
    if kind(&language_tests) != 2 {
        language_tests = "{language_dir()}/../tests/lang"
    }
    if kind(&language_tests) == 2 {
        args.push(language_tests.take())
    }
    tests := "{root}/dev/tests"
    if kind(&tests) != 2 {
        tests = project_path("tests", "kapp/tests")
    }
    if kind(&tests) == 2 && real(&tests) != real(engine_file("dev/tests")) {
        args.push(tests.take())
    }
    if !options.asan {
        args.push("--plain")
    }
    return run(*args)
}
