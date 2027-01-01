package builder

import "std:os"
import "std:process"
import "std:strings"
import "std:fmt"
import "std:time"
import "std:temp"

fun watch_skip(name: &string) -> bool {
    return name == ".git" || name == ".build" || name == "__pycache__" || name == "node_modules" || name == "archive" || name == ".cache" || name == ".kontur-state" || strings.starts(name, ".watch-")
}

fun watch_extension(path: &string) -> bool {
    ext := strings.to_lower(os.path_ext(path))
    for e in &list[string] {
        ".k", ".c", ".h", ".m", ".toml", ".manifest", ".png", ".ttf", ".txt", ".json"
    } {if ext == e {
        return true
    }}
    return false
}

fun watch_walk(path: &string, snapshot: *map[string, string], depth: int = 0) -> void or string {
    if depth > 64 {
        return fail "watch tree too deep: {path}"
    }
    if kind(path) != 2 {
        return ok
    }
    switch result_value in list_dir(path) {
    case fail:
        e := result_value

        if kind(path) == 0 {
            return ok
        }
        return fail e

    case ok:
        names := result_value

        for name in &names {
            if watch_skip(name) {
                continue
            }
            full := "{path}/{name}"
            if kind(&full) == 2 {
                if !is_link(&full) {
                    watch_walk(&full, *snapshot, depth + 1)?
                }
            }
            else if watch_extension(name) {
                modified := stamp(&full)
                if modified >= 0 {
                    snapshot[full] = "{modified}:{file_size(&full)}"
                }
            }
        }
        return ok
    }

    return ok
}

fun snapshot(roots: *list[string]) -> map[string, string] or string {
    result: map[string, string]
    for path in &roots {
        watch_walk(path, *result)?
    }
    return ok result
}

fun watch_renderer() -> RendererChoice or string {
    if options.renderer != "" {
        return renderer_preset("linux", options.renderer)
    }
    if kind(options.manifest) == 1 {
        settings := project_values(options.manifest)?
        if settings.has("renderers.linux") {
            return manifest_renderer(*settings, "linux")
        }
    }
    return renderer_preset("linux", "gl")
}

fun watch_build() -> void or string {
    defines: list[string]
    if options.source == game_directory() {
        data := manifest_load(options.manifest)?
        prepare_project_config(*data)?
        fonts()?
        defines = build_defines(*data)
        renderer := selected_renderer(*data, "linux", options.renderer)?
        defines.push("-Drenderer={renderer.selector}")
        flags := renderer_flags(renderer.chain)
        append_flags(*defines, *flags)
    } else {
        for entry in &options.defines {
            defines.push("-D{entry}")
        }
        if options.renderer != "" || options.hot || options.hot_module {
            renderer := watch_renderer()?
            defines.push("-Drenderer={renderer.selector}")
            flags := renderer_flags(renderer.chain)
            append_flags(*defines, *flags)
        }
    }
    ensure_compiler()?
    command: list[string] = { (options.compiler).clone(), "build-source", (options.source).clone(), options.asan ? "--asan" : "--dev", "--jobs", (options.jobs).clone()}
    append_more(*command, options.native_options)
    if options.cc != "" {
        command.push("--cc")
        command.push((options.cc).clone())
    }
    if options.module {
        command.push("--shared")
    }
    if options.hot_module {
        command.push("--hot-module")
    }
    else if options.hot {
        command.push("--hot")
    }
    append_flags(*command, *defines)
    command.push("-o")
    command.push((options.output).clone())
    return run(*command)
}

fun watch_application(generation: int) -> process.Handle or string {
    set_env("KONTUR_DEV_WATCH", "1")?
    set_env("KONTUR_DEV_SNAPSHOT", "{options.output}.dev-state.json")?
    set_env("KONTUR_DEV_BUILD_LOG", "{options.output}.build.log")?
    set_env("KONTUR_DEV_RESTART", generation > 1 ? "1" : "0")?
    set_env("KONTUR_HOT_MODULE", "{options.output}.hot.so")?
    set_env("KONTUR_HOT_BASE", "{options.output}.hot.bodies")?
    args: list[string] = { (options.output).clone()}
    append_flags(*args, *options.arguments)
    return start(*args)
}

fun checkpoint(child: &process.Handle) -> bool {
    if child == process.empty() || poll(child) != -1 {
        return true
    }
    switch result_status in signal(child, true) {
    case fail:

        fmt.println("watch: checkpoint signal failed; application retained")
        return false

    case ok:
    }

    status := wait(child, 15)
    if status == -1 {
        fmt.println("watch: application still saving; leaving it running")
        return false
    }
    if status != 0 {
        fmt.println("watch: application exited with an error; restart cancelled")
        return false
    }
    return true
}

fun watch_cleanup(child: *process.Handle, building: *process.Handle, pending: &string) {
    if building != process.empty() {
        _ = signal(building)
        _ = wait(building)
        forget(building)
        building = process.empty()
    }
    if child != process.empty() {
        _ = checkpoint(child)
        forget(child)
        child = process.empty()
    }
    _ = watch_remove_pending(pending)
    _ = watch_remove_pending("{pending}.so")
}

fun watch_remove_pending(path: &string) -> void or string {
    remove(path)?
    remove("{path}.c")?
    remove("{path}.hot.bodies")?
    return remove("{path}.hot")
}

fun watch_host_change(current, previous: *map[string, string]) -> bool {
    for path, stamp in &current {
        ext := os.path_ext(path)
        name := os.path_base(path)
        boot := ext == ".c" || ext == ".h" || ext == ".m" || path == options.manifest || path == game_entry || name == "game_manifest.k"
        if boot && (!previous.has(path) || previous[path] != stamp) {
            return true
        }
    }
    for path, _ in &previous {
        ext := os.path_ext(path)
        name := os.path_base(path)
        boot := ext == ".c" || ext == ".h" || ext == ".m" || path == options.manifest || path == game_entry || name == "game_manifest.k"
        if boot && !current.has(path) {
            return true
        }
    }
    return false
}

fun watch_source() -> void or string {
    if options.source == "" || options.output == "" {
        return fail "watch-source needs SOURCE and --output FILE"
    }
    if options.run && (host_os() != "linux" || options.module) {
        return fail "--run supports Linux system programs; module hosts run separately"
    }
    if options.reuse && (!options.run || kind(options.output) != 1) {
        return fail "--reuse needs --run and an existing debug executable"
    }
    if kind(options.source) == 0 {
        return fail "watch source does not exist: {options.source}"
    }
    if options.watch_roots.len == 0 {
        options.watch_roots.push((root).clone())
        directory := kind(options.source) == 2 ? options.source.clone() : os.path_dir(options.source)
        if directory != root && !strings.starts(&directory, "{root}/") {
            options.watch_roots.push(directory.clone())
        }
    }
    for path in &options.watch_roots {
        if kind(path) != 2 {
            return fail "watch root does not exist: {path}"
        }
    }
    mkdir(os.path_dir(options.output))?
    automatic := options.run && !options.module
    host_schema := read("{options.output}.hot") or ""
    if automatic && host_schema == "" {
        options.reuse = false
    }
    backend: ServerBackend
    server_config: ServerConfig
    if options.source == game_directory() {
        data := manifest_load(options.manifest)?
        server_config = data.server.clone()
        backend = server_backend_start(&server_config)?
    }
    defer {
        _ = server_backend_stop(*backend)
    }
    build_log := "{options.output}.build.log"
    remove(&build_log)?
    write(&build_log, "")?
    log_offset: int
    pending := "{os.path_dir(options.output)}/.watch-{os.path_base(options.output)}"
    seen := snapshot(*options.watch_roots)?
    attempted, building: map[string, string]
    child, future: process.Handle
    generation: int
    defer watch_cleanup(*child, *future, &pending)
    changed := time.now()
    build_started, checkpoint_at: i64
    building_module, host_ready: bool
    force_host := automatic && !options.reuse
    building_output := pending.clone()
    if options.reuse {
        if automatic {
            remove("{options.output}.hot.so")?
        }
        generation = 1
        child = watch_application(generation)?
        attempted = seen.clone()
    }
    fmt.println("watch: watching sources; Ctrl+C to stop")
    for !os.stopping() {
        temp.reset()
        if future != process.empty() {
            emit_delta(&build_log, *log_offset)
        }
        if server_config.enabled {
            server_watch_tick(&server_config, *backend)?
        }
        current := snapshot(*options.watch_roots)?
        if !same_hashes(*current, *seen) {
            if automatic && watch_host_change(*current, *seen) {
                force_host = true
            }
            seen = current
            changed = time.now()
        }
        if host_ready && !same_hashes(*building, *seen) {
            watch_remove_pending(&building_output)?
            host_ready = false
            force_host = automatic
        }
        if future != process.empty() && poll(future) != -1 {
            emit_delta(&build_log, *log_offset)
            status := poll(future)
            forget(future)
            future = process.empty()
            if status == 0 && same_hashes(*building, *seen) {
                schema := read("{building_output}.hot") or ""
                if automatic && schema == "" {
                    return fail "watch: compiler did not produce hot reload metadata"
                }
                if building_module && schema == host_schema {
                    rename(&building_output, "{options.output}.hot.so")?
                    rename("{building_output}.hot", "{options.output}.hot.so.hot")?
                    generation += 1
                    fmt.println("watch: published generation {generation}: {options.output}.hot.so (code; process retained)")
                } else if building_module {
                    force_host = true
                    fmt.println("watch: state, procedure set or native/runtime changed; rebuilding host")
                } else {
                    host_ready = true
                    checkpoint_at = 0
                }
                fmt.println("watch: build {time.since(build_started):.3}s")
            } else if status == 0 {
                if automatic && !building_module {
                    force_host = true
                }
                fmt.println("watch: sources changed during build; rebuilding before publish")
            }
            else {
                os.append_file(&build_log, "\n[build:error] build failed (exit {status}); previous version retained\n")?
                emit_delta(&build_log, *log_offset)
                fmt.println("watch: build failed; previous version retained")
            }
            if !host_ready {
                watch_remove_pending(&building_output)?
            }
        }
        if host_ready && time.since(checkpoint_at) >= 1 {
            checkpoint_at = time.now()
            if checkpoint(child) {
                if child != process.empty() {
                    forget(child)
                    child = process.empty()
                }
                rename(&building_output, options.output)?
                if automatic {
                    rename("{building_output}.hot", "{options.output}.hot")?
                    rename("{building_output}.hot.bodies", "{options.output}.hot.bodies")?
                    host_schema = read("{options.output}.hot")?
                    remove("{options.output}.hot.so")?
                }
                host_ready = false
                force_host = false
                generation += 1
                if options.run {
                    child = watch_application(generation)?
                }
                fmt.println("watch: published generation {generation}: {options.output}")
                watch_remove_pending(&building_output)?
            }
        }
        if child != process.empty() && poll(child) != -1 {
            status := poll(child)
            forget(child)
            child = process.empty()
            if status != 0 {
                exit_status = status
                return fail "application exited: {status}"
            }
            return ok
        }
        if future == process.empty() && !host_ready && (force_host || !same_hashes(*attempted, *seen)) && time.since(changed) >= 0.2 {
            building = seen.clone()
            attempted = seen.clone()
            build_started = time.now()
            building_module = automatic && child != process.empty() && !force_host
            building_output = (building_module ? "{pending}.so" : pending).clone()
            command: list[string] = {executable.clone()}
            // The integrated CLI dispatches builder subcommands through the
            // original project root, including the selected game manifest.
            if project_mode {
                command.push("project-tool")
                command.push(root.clone())
            }
            command.push("watch-build")
            command.push(options.source.clone())
            command.push("--compiler")
            command.push(options.compiler.clone())
            if !project_mode || kind(options.manifest) == 1 {
                command.push("--manifest")
                command.push(options.manifest.clone())
            }
            command.push("--output")
            command.push(building_output.clone())
            command.push("--jobs")
            command.push(options.jobs.clone())
            append_more(*command, options.native_options)
            if automatic {
                command.push(building_module ? "--hot-module" : "--hot")
            }
            if options.asan {
                command.push("--asan")
            }
            if options.cc != "" {
                command.push("--cc")
                command.push((options.cc).clone())
            }
            if options.module {
                command.push("--module")
            }
            if options.renderer_explicit {
                command.push("--renderer")
                command.push((options.renderer).clone())
            }
            for define in &options.defines {
                command.push("-D{define}")
            }
            remove(&build_log)?
            log_offset = 0
            future = start(*command, &build_log)?
            force_host = false
        }
        time.sleep(0.1)
    }
    return ok
}
