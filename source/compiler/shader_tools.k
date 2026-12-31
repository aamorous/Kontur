when build.os != "web" {
    @safe extern fun kc_sh_installed() -> int

    struct ShTool {
        path, identity: int
        bundled: bool
    }

    struct ShResult {
        code, output, error: int
        args: list[string]
    }

    sh_tools: map[string, ShTool]
    sh_versions: map[string, string]
    sh_bundle: int
    sh_install_dir: int
    sh_bundle_checked: bool
    sh_validator: int

    fun st_run(command: int) -> ShResult {
        native := kc_cli_capture(command, 0)
        result := ShResult{code: kc_cli_result(native, 0), output: kc_cli_result(native, 1), error: kc_cli_result(native, 2)}
        if result.code != 0 {
            result.args = sh_strings(command)
        }
        kc_cli_release(command)
        return result
    }

    fun st_paths(name: &string) -> list[string] {
        out: list[string]
        value := kc_path_environment(tc_native_text(name))
        if value == 0 {
            return out
        }
        sep := kc_sp_host_windows() ? u8(';') : u8(':')
        text := tr_text(value)
        start := 0
        for i in 0..text.len + 1 {
            if i == text.len || text[i] == sep {
                out.push(i == start ? "." : text[start..i].clone())
                start = i + 1
            }
        }
        return out
    }

    fun st_lookup(name: &string) -> int {
        for dir in &st_paths("PATH") {
            path := sh_filesystem(2, sh_store(dir), sh_store(name))
            if sh_filesystem(3, path) != 0 {
                return sh_filesystem(0, path)
            }
            if kc_sp_host_windows() {
                exe := sh_store("{tr_text(path)}.exe")
                if sh_filesystem(3, exe) != 0 {
                    return sh_filesystem(0, exe)
                }
            }
        }
        return 0
    }

    // An explicitly empty variable selects the separate SDK tools.
    fun st_bundle() -> int {
        if sh_bundle_checked {
            return sh_bundle
        }
        sh_bundle_checked = true
        configured := kc_path_environment(tc_native_text("KONTUR_SHADERC"))
        if configured != 0 {
            if tr_text(configured).len != 0 {
                sh_bundle = sh_filesystem(0, configured)
            }
            return sh_bundle
        }
        sh_bundle = st_lookup("kontur-shaderc")
        if sh_bundle == 0 && sh_validator == 0 && (st_lookup("glslangValidator") == 0 ||
            st_lookup("spirv-opt") == 0 || st_lookup("spirv-val") == 0 || st_lookup("spirv-cross") == 0) {
            installed := tr_text(kc_sh_installed())
            if installed.len != 0 && installed[0] == '!' {
                kc_cli_write(sh_store("kontur-shaderc: {installed[1..]}\n"), true)
            } else if installed.len != 0 {
                path := sh_store(&installed)
                if kc_path_kind(path) == 2 {
                    sh_install_dir = path
                } else {
                    sh_bundle = path
                }
            }
        }
        return sh_bundle
    }

    fun st_resolve(name: &string) -> ShTool {
        if name == "glslangValidator" && sh_validator != 0 {
            path := sh_filesystem(3, sh_validator) != 0 ? sh_filesystem(0, sh_validator) : st_lookup(tr_text(sh_validator))
            return ShTool{path: path}
        }
        if name == "glslangValidator" || name == "spirv-opt" || name == "spirv-val" ||
        name == "spirv-cross" || name == "tint" || name == "dxc" || name == "dxv" {
            bundle := st_bundle()
            if bundle != 0 {
                return ShTool{path: sh_filesystem(3, bundle) != 0 ? bundle : 0, bundled: true}
            }
            if sh_install_dir != 0 && (name == "glslangValidator" || name == "spirv-opt" ||
                name == "spirv-val" || name == "spirv-cross") {
                path := package_child(sh_install_dir, kc_sp_host_windows() ? "{name}.exe" : name)
                if kc_path_kind(path) == 1 {
                    return ShTool{path: path}
                }
            }
        }
        return ShTool{path: st_lookup(name)}
    }

    export fun kc_host_program(name: int, bundled: bool) -> bool {
        if bundled {
            return st_resolve(tr_text(name)).path != 0
        }
        return st_lookup(tr_text(name)) != 0
    }

    // DXC loads its implementation dynamically. Include changes to libraries
    // even when the driver executable and its version string stayed the same.
    fun st_dxc(id: *string, path: int) {
        parent := sh_filesystem(1, path)
        dirs: list[string] = {tr_text(parent), tr_text(sh_filesystem(2, sh_filesystem(1, parent), sh_store("lib")))}
        for env in & {"LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH", "PATH"} {
            for dir in st_paths(env) {
                dirs.push(dir)
            }
        }
        seen: map[string, bool]
        for dir in &dirs {
            for name in & {"libdxcompiler.so", "libdxil.so", "libdxcompiler.dylib", "libdxil.dylib", "dxcompiler.dll", "dxil.dll"} {
                lib := sh_filesystem(2, sh_store(dir), sh_store(name))
                if sh_filesystem(3, lib) == 0 {
                    continue
                }
                absolute := sh_filesystem(0, lib)
                key := tr_text(absolute)
                if !seen.has(&key) {
                    id.push("|{sh_file_identity(absolute)}")
                    seen[key] = true
                }
            }
        }
    }

    fun st_apple(id: *string, path: int) {
        sdk := tc_text(13, 0) == "ios" ? "iphoneos" : "macosx"
        for name in & {"metal", "metallib"} {
            result := st_run(host_args({tr_text(path), "-sdk", sdk.clone(), "--find", name.clone()}))
            if result.code == 0 {
                exe := sh_store(sh_trim(tr_text(result.output)))
                if sh_filesystem(3, exe) != 0 {
                    id.push("|{sh_file_identity(exe)}")
                }
            }
        }
    }

    // The bundled executable serves several tools. Probe its version once
    // per resolved path and execute exactly the file we fingerprinted.
    fun st_version(path: int) -> string {
        key := tr_text(path)
        if previous := sh_versions.get(&key) {
            return previous.clone()
        }
        result := st_run(host_args({key.clone(), "--version"}))
        version := "{sh_file_identity(path)}:{tr_text(result.output)}:{tr_text(result.error)}"
        sh_versions[key] = version.clone()
        return version
    }

    fun st_tool(name: &string) -> ShTool {
        if previous := sh_tools.get(name) {
            return previous
        }
        tool := st_resolve(name)
        if tool.path != 0 {
            id := st_version(tool.path)
            if (name == "dxc" || name == "dxv") && !tool.bundled {
                st_dxc(*id, tool.path)
            } else if name == "xcrun" {
                st_apple(*id, tool.path)
            }
            tool.identity = sh_store(&id)
        }
        sh_tools[name.clone()] = tool
        return tool
    }

    fun st_start(name: &string) -> int {
        tool := st_tool(name)
        command := kc_cli_args()
        kc_cli_push(command, tool.path != 0 ? tool.path : sh_store(name))
        if tool.bundled {
            kc_cli_push(command, sh_store(name))
        }
        return command
    }

    fun sv_execute(job, command: int, capture: bool, source: &string = "") -> int {
        result := st_run(command)
        if result.code == 0 {
            return capture ? result.output : sh_store("")
        }
        origin := kc_shader_job_field(job, 1)
        detail := "{tr_text(result.output)}{tr_text(result.error)}"
        // The driver may be a symlink, a wrapper or a bundled tool.
        if source.len != 0 {
            tc_error(origin, (kc_english() ? "shader {path_leaf(source)} failed to compile: {detail}" : "шейдер {path_leaf(source)} не собрался: {detail}"))
        } else {
            tc_error(origin, "embed.shader: {path_leaf(result.args[0])}: {detail}")
        }
        return 0
    }
}
