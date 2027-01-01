package builder

import "std:os"
import "std:fmt"
import "std:strings"
import "std:crypto"

fun ensure_compiler() -> void or string {
    if project_engine != "" && kind(options.compiler) == 1 {
        return ok
    }
    standard := "{language_dir()}/kontur{suffix()}"
    if kind(options.compiler) == 1 && (options.compiler != standard || stamp(options.compiler) >= stamp("{language_dir()}/kontur.c")) {
        return ok
    }
    mkdir(os.path_dir(options.compiler))?
    command := shell_words(env("CC", host_os() == "windows" ? "gcc" : "cc"))?
    pending := "{strings.trim_suffix(options.compiler, ".exe")}.next{suffix()}"
    command.push("-O2")
    command.push("-o")
    command.push((pending).clone())
    command.push("{language_dir()}/kontur.c")
    command.push("-lm")
    if host_os() != "windows" {
        command.push("-pthread")
    }
    run(*command)?
    return rename(&pending, options.compiler)
}

fun build_flags(data: *Manifest) -> list[string] {
    out := options.native_options.clone()
    if options.incremental {
        out.push("--incremental")
    }
    if options.cache_info {
        out.push("--cache-info")
    }
    if options.no_cache {
        out.push("--no-cache")
    }
    if options.asan {
        out.push("--asan")
    } else if options.debug {
        out.push("--debug")
    } else if options.dev {
        out.push("--dev")
    }
    if options.size || (!options.dev && data.optimize[options.target] == "size") {
        out.push("--size")
    }
    defines := build_defines(*data)
    append_flags(*out, *defines)
    if options.renderer_chain != "" {
        renderers := renderer_flags(options.renderer_chain)
        append_flags(*out, *renderers)
    }
    return out
}

fun build_defines(data: *Manifest) -> list[string] {
    out: list[string]
    flags: map[string, string]
    for name, value in &data.defines {
        flags[name] = (value).clone()
    }
    for entry in &options.defines {
        at := strings.index(entry, "=") or -1
        if at < 0 {
            flags[entry] = "true"
        }
        else {
            flags[entry[0..at]] = (entry[at + 1..entry.len]).clone()
        }
    }
    if !flags.has("audio_web") {
        flags["audio_web"] = (data.audio.web).clone()
    }
    if !flags.has("network_server") {
        flags["network_server"] = data.network.server.clone()
    }
    if !flags.has("network_client") {
        flags["network_client"] = data.network.client.clone()
    }
    if !flags.has("store_android") {
        flags["store_android"] = (data.store.android).clone()
    }
    if !flags.has("store_web") {
        flags["store_web"] = (data.store.web).clone()
    }
    names: list[string]
    for name, _ in &flags {
        names.push((name).clone())
    }
    sort_strings(*names)
    for name in &names {
        out.push("-D{name}={flags[name]}")
    }
    return out
}

fun licenses(out: &string) -> void or string {
    for pair in &list[string] {
        "assets/fonts/Inter-OFL.txt", "assets/fonts/OpenGost-OFL.txt", "platform/window/LICENSE", "vendor/nanosvg/LICENSE.txt"
    } {
        if pair == "assets/fonts/OpenGost-OFL.txt" && kind(source_path("assets/fonts/opengost-type-a.ttf")) != 1 && kind(source_path("assets/fonts/opengost-type-a-upright.ttf")) != 1 {
            continue
        }
        destination := os.path_base(pair)
        if pair == "platform/window/LICENSE" {
            destination = "window-LICENSE.txt"
        }
        if pair == "vendor/nanosvg/LICENSE.txt" {
            destination = "nanosvg-LICENSE.txt"
        }
        copy(source_path(pair), "{out}/{destination}")?
    }
    if kind(source_path("assets/fonts/Mono.ttf")) == 1 {
        copy(source_path("assets/fonts/Mono-OFL.txt"), "{out}/Mono-OFL.txt")?
    }
    if kind(source_path("assets/fonts/FiraMono-Regular.otf")) == 1 {
        copy(source_path("assets/fonts/FiraMono-OFL.txt"), "{out}/FiraMono-OFL.txt")?
    }
    // Native parser dependencies keep their upstream redistribution notices.
    parsers := engine_file("vendor/syntax-tree")
    if kind("{parsers}/sources.json") == 1 {
        copy("{parsers}/sources.json", "{out}/syntax-tree-SOURCES.txt")?
        for name in &list[string] {
            "core", "go", "c", "cpp", "lua", "python", "rust", "javascript", "typescript", "json"
        } {
            notice := name == "lua" ? "LICENSE.md" : "LICENSE"
            copy("{parsers}/{name}/{notice}", "{out}/syntax-tree-{name}-LICENSE.txt")?
        }
        copy("{parsers}/core/lib/src/unicode/LICENSE", "{out}/syntax-tree-Unicode-LICENSE.txt")?
    }
    // Optional application dictionary: retain its binary redistribution notice.
    dictionary := project_path("scripts/drawing/hyphenru", "kapp/lib/hyphenru")
    if kind("{dictionary}/LICENSE.ru-patterns.txt") == 1 {
        copy("{dictionary}/LICENSE.ru-patterns.txt", "{out}/ru-hyphenation-LICENSE.txt")?
        copy("{dictionary}/README.md", "{out}/ru-hyphenation-NOTICE.txt")?
    }
    text := read(engine_file("vendor/stb/stb_truetype.h"))?
    lines := strings.split(&text, "\n")
    found := false
    notice: string
    for line in &lines {
        if strings.starts(line, "This software is available under 2 licenses") {
            found = true
            notice = ""
        }
        if found {
            notice.push(line)
            notice.push("\n")
        }
    }
    if !found {
        return fail "stb license notice is missing"
    }
    return write("{out}/stb-LICENSE.txt", strings.trim_suffix(&notice, "*/\n\n"))
}

fun append_flags(command: *list[string], flags: *list[string]) {
    for flag in &flags {
        command.push((flag).clone())
    }
}

fun append_more(command: *list[string], flags: &list[string]) {
    for flag in &flags {
        command.push((flag).clone())
    }
}

fun build_application() -> void or string {
    valid := false
    for target in &platforms() {
        if target == options.target {
            valid = true
        }
    }
    if !valid {
        return fail "unknown target {options.target}"
    }
    if options.watch && (host_os() != "linux" || options.target != "linux" || options.check) {
        return fail "--watch needs Linux development without --check"
    }
    if options.watch {
        options.debug = true
    }
    if options.package_only && options.target != "android" {
        return fail "--package-only is available for Android"
    }
    data := manifest_load(options.manifest)?
    renderer := selected_renderer(*data, options.target, options.renderer)?
    options.renderer = renderer.selector.clone()
    options.renderer_chain = renderer.chain.clone()
    if options.d3d12_dxbc && (options.target != "windows" || !renderer_has(options.renderer_chain, "d3d12")) {
        return fail "--d3d12-dxbc requires a Windows renderer chain containing d3d12"
    }
    if options.sign != "" && options.target != "macos" && options.target != "ios" {
        return fail "--sign is an Apple signing identity"
    }
    if options.out == "" {
        options.out = "{build_dir()}/qet-{options.target}"
    }
    mkdir(options.out)?
    fonts()?
    selected := asset_files(*data)?
    stage_assets(*selected, options.out)?
    generated := atlas_build(data.atlas, app_assets_dir(), "{options.out}/assets")?
    for path in &generated {
        selected.push((path).clone())
    }
    catalog := catalog_build(app_assets_dir(), "{options.out}/assets", &selected, data.resources.late)?
    selected.push((catalog.catalog).clone())
    prepare_project_config(*data)?
    ensure_compiler()?
    setup_shaders()?
    licenses(options.out)?
    flags := build_flags(*data)
    if options.target == "linux" {
        return linux_build(*data, *flags)
    }
    if options.target == "web" {
        return web_build(*data, *catalog.startup, *flags)
    }
    if options.target == "android" {
        return android_build(*data, *selected, *flags)
    }
    return desktop_build(*data, *selected, *flags)
}

fun linux_build(data: *Manifest, flags: *list[string]) -> void or string {
    arch := options.arch == "" ? host_arch() : (options.arch).clone()
    if kind(project_path("scripts/modeling/cad", "kapp/lib/cad")) == 2 {
        _ = bundle_library("linux", &arch, "cad", options.out)?
    }
    if kind(project_path("scripts/formats/pdfread", "kapp/lib/pdfread")) == 2 {
        reader := android_library_selected(*data.android, "mupdf") ? "mupdf" : "pdfium"
        _ = bundle_library("linux", &arch, reader, options.out)?
    }
    binary := "{options.out}/{artifact_stem(data.output_name)}"
    command: list[string] = { (options.compiler).clone(), "build-source", game_directory(), "--os", "linux", "-Drenderer={options.renderer}"}
    if options.watch {
        command.push("--hot")
    }
    if options.cc != "" {
        command.push("--cc")
        command.push((options.cc).clone())
    }
    if options.arch != "" {
        command.push("--arch")
        command.push((options.arch).clone())
    }
    append_flags(*command, *flags)
    command.push("-o")
    command.push((binary).clone())
    run(*command)?
    if options.check {
        check: list[string]
        if env("DISPLAY") == "" {
            check = {"xvfb-run", "-a", "-s", "-screen 0 1280x1024x24 -noreset"}
        }
        check.push((binary).clone())
        check.push("--check")
        run(*check)?
    }
    fmt.println(binary)
    if options.watch {
        options.source = game_directory()
        options.output = binary
        options.run = true
        options.reuse = true
        return watch_source()
    }
    return ok
}

fun web_build(data: *Manifest, selected: *list[string], flags: *list[string]) -> void or string {
    out := options.out.clone()
    worker := project_path("platform/web/cad-worker.js", "kapp/web/cad-worker.js")
    shell := os.path_dir(&worker).clone()
    if kind("{shell}/app.html") != 1 || kind(&worker) != 1 {
        return web_build_application(*data, *selected, *flags)
    }
    cad := bundle_web_cad(&out)?
    environment := clean_environment({"CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH"})?
    defer {
        _ = restore_environment(&environment)
    }
    command: list[string] = { (options.compiler).clone(), "build-source", game_directory(), "--os", "web", "--cc", "emcc", "-Drenderer={options.renderer}"}
    web_link_assets(*command, selected, &out)?
    // The CAD archive also belongs to the link step.
    command.push("--c-flag")
    command.push(cad.take())
    append_flags(*command, *flags)
    command.push("-o")
    command.push("{out}/qet.js")
    run(*command)?
    bytes: string
    if selected.len > 0 {
        bytes.push(read("{out}/qet.data")?)
    }
    for path in &list[string] {
        "{out}/qet.js", "{out}/qet.wasm", "{shell}/app.html", "{shell}/state-storage.js", worker.clone()
    } {bytes.push(read(path)?)}
    fdm_worker := "{shell}/fdm-worker.js"
    if kind(&fdm_worker) == 1 {
        bytes.push(read(&fdm_worker)?)
    }
    hash := crypto.hex(crypto.sha256(&bytes))
    id := hash[0..16]
    html := read("{shell}/app.html")?
    html = store_web_html(data.store, &html)?
    write("{out}/index.html", strings.replace(&html, "__QET_BUILD_ID__", id))?
    copy("{shell}/state-storage.js", "{out}/state-storage.js")?
    copy(&worker, "{out}/cad-worker.js")?
    remove("{out}/fdm-worker.js")?
    if kind(&fdm_worker) == 1 {
        copy(&fdm_worker, "{out}/fdm-worker.js")?
    }
    copy(source_path("assets/fonts/Inter-Regular.ttf"), "{out}/inter.ttf")?
    copy(source_path("assets/icon_192.png"), "{out}/icon.png")?
    samples := "{root}/docs/examples/web-viewer/data"
    if kind(&samples) != 2 {
        samples = project_path("examples/web-viewer/data", "kapp/web/data")
    }
    for name in &list[string] {
        "reference.qet", "pdf-demo.qet"
    } {copy("{samples}/{name}", "{out}/{name}")?}
    // Older viewers load loose GLBs. Current projects embed their models
    // and keep the comparison GLBs exclusively in the test fixtures.
    examples := project_path("scripts/modeling/examples3d/data", "kapp/lib/examples3d/data")
    for model in &list[string] {
        "contactor", "din_breakers", "flange"
    } {
        source := "{examples}/{model}.glb"
        target := "{out}/examples3d/{model}.glb"
        if kind(&source) == 1 {
            copy(&source, &target)?
        } else if kind(&target) == 1 {
            remove(&target)?
        }
    }
    fmt.println("Serve {out} over HTTP; open index.html")
    return ok
}
