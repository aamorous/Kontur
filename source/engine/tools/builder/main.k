package builder

import "std:fmt"
import "std:os"

fun main(args: list[string]) {
    host_init()
    _ = os.stopping()
    if host_os() == "windows" {
        args = windows_args()
    }
    switch e in dispatch(*args) {
    case fail:

        warn("build: {e}")
        os.exit(exit_status)

    case ok:
    }
}

fun dispatch(args: *list[string]) -> void or string {
    discover_root()?
    return dispatch_args(*args)
}

fun dispatch_args(args: *list[string]) -> void or string {
    if args.len > 0 && os.path_base(args[0]) == "tcc" {
        words: list[string]
        for i in 1..args.len {
            words.push((args[i]).clone())
        }
        return tcc_driver(*words)
    }
    if args.len > 1 && args[1] == "tcc" {
        words: list[string]
        for i in 2..args.len {
            words.push((args[i]).clone())
        }
        return tcc_driver(*words)
    }
    parse_options(*args)?
    setup_archive_tools()?
    if options.target == "server" || options.target == "server-build" || options.target == "server-restart" || options.target == "migrate" || options.target == "setup" || options.target == "command" {
        data := manifest_load(options.manifest)?
        return server_dispatch(data.server, options.target, options.name, options.arguments)
    }
    if options.target == "tls" {
        // The standalone TLS provider also serves apps with their own API 21+ launcher.
        values := parse_toml(read_config(options.manifest)?)?
        api := manifest_integer(*values, "android.min_sdk", 21, 99)?
        optimization := manifest_text(*values, "optimize.android")?
        out := (options.out == "" ? "{build_dir()}/tls-{options.android_arch}" : options.out).clone()
        mkdir(&out)?
        saved := clean_environment({"CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH"})?
        defer {
            _ = restore_environment(&saved)
        }
        path := tls_android(options.android_arch, api, &out, &optimization)?
        fmt.println(path)
        return ok
    }
    if options.target == "atlas" {
        data := manifest_load(options.manifest)?
        out := (options.out == "" ? "{build_dir()}/atlas" : options.out).clone()
        mkdir(&out)?
        selected := asset_files(*data)?
        stage_assets(*selected, &out)?
        generated := atlas_build(data.atlas, app_assets_dir(), "{out}/assets")?
        print_assets(&generated)
        return ok
    }
    if options.target == "assets" {
        return fonts()
    }
    if options.target == "manifest" {
        data := manifest_load(options.manifest)?
        out := options.out == "" ? "{game_directory()}/game_manifest.k" : options.out
        if game_entry != "" && options.out == "" {
            out = "{build_dir()}/generated/game_manifest.k"
            if !options.check {
                mkdir(os.path_dir(out))?
            }
        }
        return manifest_generate(*data, out, options.check)
    }
    if options.target == "android-manifest" {
        data := manifest_load(options.manifest)?
        renderer := selected_renderer(*data, "android", options.renderer)?
        options.target = "android"
        options.renderer = renderer.selector.clone()
        options.renderer_chain = renderer.chain.clone()
        out := (options.out == "" ? "{build_dir()}/android-manifest.xml" : options.out).clone()
        android_write_manifest(*data, &out)?
        fmt.println(out)
        return ok
    }
    if options.target == "web-manifest" {
        data := manifest_load(options.manifest)?
        if data.web.short_name == "" {
            return fail "web.short_name is required to generate a web manifest"
        }
        out := options.out == "" ? "{build_dir()}/manifest.webmanifest" : options.out.clone()
        mkdir(os.path_dir(&out))?
        return atomic_write(&out, web_manifest(*data))
    }
    if options.target == "check-scripts" {
        return check_project_scripts()
    }
    if options.android_bundle && options.check {
        data := manifest_load(options.manifest)?
        renderer := selected_renderer(*data, "android", options.renderer)?
        options.renderer = renderer.selector.clone()
        options.renderer_chain = renderer.chain.clone()
        android_write_manifest(*data, "{options.out}/AndroidManifest.xml")?
        fmt.println("AAB configuration and Android manifest checked; signing and bundletool downloads were not invoked")
        return ok
    }
    if options.target == "watch-source" {
        return watch_source()
    }
    if options.watch && options.source != "" {
        if options.out == "" {
            options.out = "{build_dir()}/watch-{os.path_base(options.source)}"
        }
        options.output = "{options.out}/game"
        options.run = true
        return watch_source()
    }
    if options.target == "watch-build" {
        return watch_build()
    }
    if options.target == "shaders" {
        folder := shader_tools()?
        fmt.println(options.executable_only ? "{folder}/kontur-shaderc{suffix()}" : folder)
        return ok
    }
    if options.target == "xz" {
        binary := xz_binary()?
        fmt.println(binary)
        return ok
    }
    if options.target == "check" {
        return check_all()
    }
    if options.target == "package-builder" {
        return package_builder()
    }
    if options.target == "pack-library" {
        arch := options.arch == "" ? host_arch() : (options.arch).clone()
        packed := pack_library(options.source, &arch)?
        if options.out != "" {
            copy(&packed, options.out)?
            packed = (options.out).clone()
        }
        fmt.println(packed)
        return ok
    }
    if options.target == "assets-list" {
        data := manifest_load(options.manifest)?
        selected := asset_files(*data, options.assets_root)?
        print_assets(&selected)
        return ok
    }
    return build_application()
}

// Type-check the same script configuration and conditional branches as the host build.
// This prepares embedded resources but never links or starts the application.
fun check_project_scripts() -> void or string {
    data := manifest_load(options.manifest)?
    options.target = host_os()
    renderer := selected_renderer(*data, options.target, options.renderer)?
    options.renderer = renderer.selector.clone()
    options.renderer_chain = renderer.chain.clone()
    fonts()?
    prepare_project_config(*data)?
    ensure_compiler()?
    setup_shaders()?
    command: list[string] = {options.compiler.clone(), "check", game_directory(), "-Drenderer={options.renderer}"}
    // check accepts semantic debug/target flags, not code-generation --size.
    if options.asan {
        command.push("--asan")
    } else if options.debug {
        command.push("--debug")
    }
    flags := build_defines(*data)
    append_flags(*command, *flags)
    renderers := renderer_flags(options.renderer_chain)
    append_flags(*command, *renderers)
    if options.arch != "" {
        command.push("--arch")
        command.push(options.arch.clone())
    }
    run(*command)?
    return ok
}

pub fun project_entry(args: list[string]) {
    host_init()
    _ = os.stopping()
    if host_os() == "windows" {
        args = windows_args()
    }
    if os.path_base(args[0]) == "tcc" {
        switch reason in dispatch_args(*args) {
        case fail:
            warn(&reason)
            os.exit(exit_status)
        case ok:
        }
        return
    }
    switch reason in project_command(*args) {
    case fail:
        warn("kontur: {reason}")
        os.exit(exit_status)
    case ok:
    }
}
