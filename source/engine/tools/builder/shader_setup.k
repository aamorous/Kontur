package builder

import "std:fmt"

// Pin the GitHub source archives, including the headers matched by SPIRV-Tools.
// Verify each archive before running the upstream CMake and Python build steps.
struct ShaderSource {
    repo, revision, sha256: string
}

fun shader_sources() -> list[ShaderSource] {
    return {
        {
            "SPIRV-Headers", "496543121ce6419f23d6fa5d7194ba66c36212d2", "a9bb9c48713245eacf97cc539b6f1d45405a92d8813f8b82e635f0a085ee9898"
        },
        {
            "SPIRV-Tools", "ef96ed763b43b59b33b31b362f09a02b729fa1c9", "82c62146083fd558735a3171cf97cfc47903ca7d368482e87f94bd44883c0f00"
        },
        {
            "SPIRV-Cross", "a0fba56c34a6700f1724bf9b751da5b488a3775c", "1e79592b0a498ffb854f7d71e0d5811fcedb87a25201644bbf5dbba438e01264"
        },
        {
            "glslang", "e1b562a8bed273a02f30b59b66a5d499793cede5", "907174a24713c6202c146f164bf81783f1fbc79c8cb821a30f18f159eb980312"
        }
    }
}

fun shader_programs() -> list[string] {
    return {"glslangValidator", "spirv-opt", "spirv-val", "spirv-cross"}
}

fun shader_install_path() -> string {
    return absolute("{cache_home()}/shader-tools/khronos/{host_os()}-{host_arch()}")
}

fun shader_receipt(folder: &string) -> string or string {
    record: string = "kontur-shaders-1\n"
    for pin in &shader_sources() {
        record.push("{pin.repo} {pin.sha256}\n")
    }
    if is_link(folder) || is_link("{folder}/bin") {
        return fail "unexpected link in shader tools cache"
    }
    programs := shader_programs()
    files := list_dir("{folder}/bin")?
    if files.len != programs.len {
        return fail "unexpected contents of shader tools directory"
    }
    for name in &programs {
        path := "{folder}/bin/{name}{suffix()}"
        if kind(&path) != 1 || is_link(&path) {
            return fail "missing shader tool: {path}"
        }
        hash := digest(&path)?
        record.push("{name} {hash}\n")
    }
    return ok record
}

fun verify_shader_install(folder: &string) -> void or string {
    receipt := "{folder}/SHA256SUMS"
    if kind(&receipt) != 1 || is_link(&receipt) || read(&receipt)? != shader_receipt(folder)? {
        return fail "shader tools are missing or changed. Run kontur setup shaders"
    }
    return ok
}

fun shader_probe(folder: &string) -> void or string {
    for name in &shader_programs() {
        args: list[string] = {"{folder}/bin/{name}{suffix()}", name == "spirv-cross" ? "--revision" : "--version"}
        run(*args, echo: false)?
    }
    return ok
}

fun shader_source_install(work, stage: &string) -> void or string {
    for name in & {"curl", "cmake"} {
        if which(name) == "" {
            return fail "kontur setup shaders needs curl, CMake 3.22.1+, a C++17 compiler and Python 3 (missing {name})"
        }
    }
    parallel := min(jobs()?, 4)
    output := "{work}/bin"
    mkdir(&output)?
    sources: map[string, string]
    for pin in &shader_sources() {
        fmt.println("KhronosGroup/{pin.repo} {pin.revision}")
        archive := "{work}/{pin.repo}.tar.gz"
        verified_download(&archive, "https://codeload.github.com/KhronosGroup/{pin.repo}/tar.gz/{pin.revision}", pin.sha256)?
        unpack: list[string] = {"cmake", "-E", "chdir", work.clone(), "cmake", "-E", "tar", "xzf", archive}
        run(*unpack, echo: false)?
        sources[pin.repo.clone()] = "{work}/{pin.repo}-{pin.revision}"
    }
    for name in & {"SPIRV-Tools", "SPIRV-Cross", "glslang"} {
        build_dir := "{work}/build-{name}"
        config: list[string] = {
            "cmake", "-S", sources[name].clone(), "-B", build_dir.clone(), "-DCMAKE_BUILD_TYPE=Release",
            "-DCMAKE_RUNTIME_OUTPUT_DIRECTORY={output}", "-DCMAKE_RUNTIME_OUTPUT_DIRECTORY_RELEASE={output}",
            "-DBUILD_SHARED_LIBS=OFF"
        }
        compile: list[string] = {"cmake", "--build", build_dir, "--config", "Release", "--parallel", "{parallel}", "--target"}
        switch name {
        case "SPIRV-Tools":
            append_more(*config, {"-DSPIRV-Headers_SOURCE_DIR={sources["SPIRV-Headers"]}", "-DSPIRV_SKIP_TESTS=ON", "-DSPIRV_WERROR=OFF", "-DSPIRV_TOOLS_USE_MIMALLOC=OFF"})
            append_more(*compile, {"spirv-val", "spirv-opt"})
        case "SPIRV-Cross":
            config.push("-DSPIRV_CROSS_ENABLE_TESTS=OFF")
            compile.push("spirv-cross")
        case "glslang":
            // Kontur runs spirv-opt and spirv-val separately.
            append_more(*config, {"-DENABLE_OPT=OFF", "-DGLSLANG_TESTS=OFF"})
            compile.push("glslang-standalone")
        }
        run(*config)?
        run(*compile)?
    }
    // Install only these four regular files. The upstream glslangValidator
    // alias can be a symlink, and some generators emit extra files in bin.
    mkdir("{stage}/bin")?
    for program in &shader_programs() {
        name := program == "glslangValidator" ? "glslang" : program.clone()
        installed := "{stage}/bin/{program}{suffix()}"
        copy("{output}/{name}{suffix()}", &installed)?
        chmod(&installed)?
    }
    write("{stage}/SHA256SUMS", shader_receipt(stage)?)?
    return shader_probe(stage)
}

fun shader_setup(args: &list[string]) -> void or string {
    mode := args.len == 4 ? args[3].clone() : ""
    if args.len != 3 && (args.len != 4 || (mode != "--check" && mode != "--remove")) {
        return fail "kontur setup shaders [--check|--remove]"
    }
    folder := shader_install_path()
    if is_link("{cache_home()}/shader-tools") || is_link("{cache_home()}/shader-tools/khronos") || is_link("{folder}.lock") {
        return fail "unexpected link in shader tools cache"
    }
    if mode == "--check" {
        verify_shader_install(&folder)?
        shader_probe(&folder)?
        fmt.println("{folder}/bin")
        return ok
    }
    lease := cache_lock("{folder}.lock")?
    previous := "{folder}.previous"
    if is_link(&folder) || is_link(&previous) {
        return fail "unexpected link in shader tools cache"
    }
    if kind(&folder) == 0 && kind(&previous) == 2 {
        rename(&previous, &folder)?
    }
    if mode == "--remove" {
        if kind(&folder) == 2 {
            remove_tree(&folder)?
        }
        if kind(&previous) == 2 {
            remove_tree(&previous)?
        }
        fmt.println("Removed local shader tools")
        return ok
    }
    switch verify_shader_install(&folder) {
    case ok:
        fmt.println("{folder}/bin")
        return ok
    case fail:
    }
    work := "{folder}.building-{pid()}"
    if kind(&work) != 0 || is_link(&work) {
        return fail "shader staging path already exists: {work}"
    }
    mkdir(&work)?
    defer {
        _ = remove_tree(&work)
    }
    stage := "{work}/install"
    shader_source_install(&work, &stage)?
    if kind(&previous) == 2 {
        remove_tree(&previous)?
    }
    if kind(&folder) == 2 {
        rename(&folder, &previous)?
    }
    switch reason in rename(&stage, &folder) {
    case fail:
        if kind(&previous) == 2 {
            rename(&previous, &folder)?
        }
        return fail reason
    case ok:
    }
    if kind(&previous) == 2 {
        remove_tree(&previous)?
    }
    fmt.println("{folder}/bin")
    return ok
}
