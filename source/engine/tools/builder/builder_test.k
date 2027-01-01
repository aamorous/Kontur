package builder

import "std:strings"
import "std:json"
import "std:crypto"
import "std:zip"

@test fun manifest_accepts_the_real_project_and_generates_safe_source() -> void or string {
    discover_root()?
    text := read(default_manifest())?
    data := manifest_parse(&text)?
    assert(data.title != "" && data.version_code > 0)
    assert(data.window.clear.len == 4)
    data.title = "Игра {{тест}} \"два\""
    source := manifest_source(*data)
    assert(strings.contains(&source, "Игра {{{{тест}}}} \\\"два\\\""))
    assert(strings.contains(&source, "fun game_scripts() -> list[system.Script] or string"))
    return ok
}

@test fun manifest_legacy_scripts_keep_factory_calls_and_order() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    data := manifest_parse(&text)?
    assert(!data.scripts_auto && data.scripts.len == 3 && data.script_order.len == 0)
    source := manifest_source(*data)
    assert(strings.contains(&source, "fun game_scripts() -> list[system.Script] or string {{\n    return ok {{project_script(), input_script(), view_script()}}\n}}"))
    assert(!strings.contains(&source, "system.scripts()"))
    return ok
}

@test fun manifest_scripts_default_to_automatic_registration() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    declaration := "scripts = [\"project_script\", \"input_script\", \"view_script\"]"
    missing := manifest_parse(strings.replace(&text, declaration, ""))?
    explicit := manifest_parse(strings.replace(&text, declaration, "scripts = \"auto\""))?
    empty_order := manifest_parse(strings.replace(&text, declaration, "script_order = []"))?
    assert(missing.scripts_auto && missing.scripts.len == 0 && missing.script_order.len == 0)
    assert(explicit.scripts_auto && explicit.scripts.len == 0)
    source := manifest_source(*missing)
    assert(strings.contains(&source, "fun game_scripts() -> list[system.Script] or string {{\n    return ok system.scripts()\n}}"))
    assert(source == manifest_source(*explicit) && source == manifest_source(*empty_order))
    assert(!strings.contains(&source, "project_script()"))
    return ok
}

@test fun manifest_automatic_script_order_uses_stems_without_factory_calls() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    declaration := "scripts = [\"project_script\", \"input_script\", \"view_script\"]"
    for mode in &list[string] {
        "", "scripts = \"auto\"\n"
    } {
        data := manifest_parse(strings.replace(&text, declaration, "{mode}script_order = [\"project\", \"input\", \"view\"]"))?
        assert(data.scripts_auto && data.script_order.len == 3)
        source := manifest_source(*data)
        assert(strings.contains(&source, "system.order_scripts(system.scripts(), {{\"project\", \"input\", \"view\"}})"))
        assert(!strings.contains(&source, "project_script()"))
    }
    return ok
}

@test fun manifest_rejects_invalid_script_modes_and_order() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    declaration := "scripts = [\"project_script\", \"input_script\", \"view_script\"]"
    for replacement in &list[string] {
        "scripts = []", "scripts = true", "scripts = 1", "scripts = \"manual\"", "scripts = \"AUTO\"",
        "scripts = [1]", "scripts = [\"first\", true]", "scripts = [\"first\", \"first\"]",
        "scripts = [\"1first\"]", "scripts = [\"bad-name\"]", "scripts = [\"\"]",
        "script_order = \"project\"", "script_order = true", "script_order = [1]",
        "script_order = [\"project\", \"project\"]", "script_order = [\"bad-name\"]",
        "script_order = [\"1project\"]", "script_order = [\"\"]",
        "{declaration}\nscript_order = []", "{declaration}\nscript_order = [\"project\"]"
    } {
        switch manifest_parse(strings.replace(&text, declaration, replacement)) {
        case fail:
        case ok:
            panic("manifest accepted invalid scripts: {replacement}")
        }
    }
    return ok
}

@test fun manifest_limits_manual_scripts_and_automatic_order_to_256_names() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    declaration := "scripts = [\"project_script\", \"input_script\", \"view_script\"]"
    names: list[string]
    for i in 0..256 {
        names.push("\"script_{i}\"")
    }
    for key in &list[string] {
        "scripts", "script_order"
    } {
        data := manifest_parse(strings.replace(&text, declaration, "{key} = [{strings.join(&names, ", ")}]"))?
        assert(key == "scripts" ? data.scripts.len == 256 : data.scripts_auto && data.script_order.len == 256)
    }
    names.push("\"script_256\"")
    for key in &list[string] {
        "scripts", "script_order"
    } {
        switch manifest_parse(strings.replace(&text, declaration, "{key} = [{strings.join(&names, ", ")}]")) {
        case fail:
        case ok:
            panic("manifest accepted 257 names in {key}")
        }
    }
    return ok
}

@test fun watch_snapshot_detects_new_renamed_and_deleted_script_files() -> void or string {
    discover_root()?
    folder := "{root}/.build/builder-watch-test-{pid()}"
    mkdir("{folder}/nested")?
    defer {
        _ = remove_tree(&folder)
    }
    roots: list[string] = { (folder).clone()}
    empty := snapshot(*roots)?
    assert(empty.len == 0)
    original := "{folder}/nested/first_script.k"
    renamed := "{folder}/nested/second_script.k"
    plain := "{folder}/nested/second.k"
    write(&original, "package game\nfile fun init() {{}}\n")?
    added := snapshot(*roots)?
    assert(added.len == 1 && added.has(original) && !same_hashes(*empty, *added))
    rename(&original, &renamed)?
    moved := snapshot(*roots)?
    assert(moved.len == 1 && moved.has(renamed) && !moved.has(original) && !same_hashes(*added, *moved))
    rename(&renamed, &plain)?
    no_suffix := snapshot(*roots)?
    assert(no_suffix.len == 1 && no_suffix.has(plain) && !same_hashes(*moved, *no_suffix))
    remove(&plain)?
    deleted := snapshot(*roots)?
    assert(deleted.len == 0 && same_hashes(*empty, *deleted) && !same_hashes(*no_suffix, *deleted))
    return ok
}

@test fun manifest_rejects_wrong_types_unknown_keys_and_unsafe_assets() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    invalid: list[string] = {
        strings.replace(&original, "version_code = 31", "version_code = true"),
        strings.replace(&original, "version_code = 31", "version_code = 0"),
        strings.replace(&original, "version = \"0.31\"", "version = \"1\""),
        strings.replace(&original, "version = \"0.31\"", "version = \"1.2+bad_name\""),
        strings.replace(&original, "width = 1000", "width = 0"),
        strings.replace(&original, "fps_counter = true", "fps_counter = 1"),
        strings.replace(&original, "clear = [0.25, 0.27, 0.3, 1.0]", "clear = [0, 0, 0, true]"),
        strings.replace(&original, "clear = [0.25, 0.27, 0.3, 1.0]", "clear = [0, 0, 0, 2]"),
        strings.replace(&original, "clear = [0.25, 0.27, 0.3, 1.0]", "clear = [.25, 0, 0, 1]"),
        strings.replace(&original, "include = []", "include = [\"../secret\"]"),
        strings.replace(&original, "include = []", "include = [\"C:/secret\"]"),
        strings.replace(&original, "include = []", "include = [\"/secret\"]"),
        strings.replace(&original, "include = []", "include = [1]"),
        strings.replace(&original, "linux = \"native\"", "linux = \"webgpu\""),
        strings.replace(&original, "scripts = [\"project_script\", \"input_script\", \"view_script\"]", "scripts = [\"project_script\", \"project_script\"]"),
        "{original}\n[unknown]\n",
        "{original}\n[game]\n",
    }
    for source in &invalid {
        switch result_value in manifest_parse(source) {
        case fail:
            e := result_value

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun manifest_effects_are_optional_and_prepare_only_the_selected_startup_provider() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    plain := manifest_parse(&original)?
    assert(plain.effects.include.len == 0 && plain.effects.max_batches == 512 && plain.effects.passes == 1)
    source := manifest_source(*plain)
    assert(strings.contains(&source, "fun game_effects() -> stream.Effects? or string") && strings.contains(&source, "ok none"))
    assert(!strings.contains(&source, "engine:effects") && !strings.contains(&source, "effects.configure"))
    configured := manifest_parse("{original}\n[effects]\ninclude=['flash','blur']\nmax_batches=96\npasses=4\n")?
    assert(configured.effects.include.len == 2 && configured.effects.max_batches == 96 && configured.effects.passes == 4)
    generated := manifest_source(*configured)
    assert(strings.contains(&generated, "import \"engine:effects\""))
    assert(strings.contains(&generated, "effects.configure({{render.EffectKind.Flash, render.EffectKind.Blur}}, 96)"))
    assert(strings.contains(&generated, "fun game_passes() -> u32 = 4"))
    defaults := manifest_parse("{original}\n[effects]\ninclude=['outline','gray','dissolve','wave','sway','grade','sharp']\n")?
    assert(defaults.effects.max_batches == 512 && defaults.effects.passes == 8)
    empty := manifest_parse("{original}\n[effects]\ninclude=[]\npasses=2\n")?
    assert(empty.effects.passes == 2 && !strings.contains(manifest_source(*empty), "engine:effects"))
    return ok
}

@test fun manifest_rejects_unknown_effects_duplicates_and_invalid_resource_budgets() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    for invalid in &list[string] {
        "include=['flahs']", "include=['Flash']", "include=['none']", "include=['flash','flash']", "include=[1]", "include='flash'",
        "include=['flash']; bad=true", "max_batches=0", "max_batches=8193", "max_batches=true", "passes=0", "passes=65", "passes='8'", "max_batch=512"
    } {
        switch result_value_1 in manifest_parse("{original}\n[effects]\n{invalid}\n") {
        case fail:
            failure := result_value_1

        case ok:
            assert(false)
        }
    }
    limits := manifest_parse("{original}\n[effects]\ninclude=['flash']\nmax_batches=8192\npasses=64\n")?
    assert(limits.effects.max_batches == 8192 && limits.effects.passes == 64)
    return ok
}

@test fun toml_handles_literal_strings_comments_unicode_and_multiline_arrays() -> void or string {
    values := parse_toml("[game]\ntitle='Контур # буквальный'\nscripts=[\n 'first', # комментарий\n \"second\\u005fscript\",\n]\nversion_code=0x1f\n")?
    assert(values["game.title"].atom.text == "Контур # буквальный")
    assert(values["game.scripts"].items[1].text == "second_script")
    assert(values["game.version_code"].atom.integer == 31)
    for text in &list[string] {
        "[game]\nx=1\nx=2", "[game]\nx='bad\n'", "[game]\nx=[1 2]", "[game]\nx=01", "[game]\nx=1.", "[game]\nx=1e", "[game]\nx=1__2", "[game]\nx=\"\\uD800\"", "game.title='x'\n[game]"
    } {
        switch result_value_2 in parse_toml(text) {
        case fail:
            e := result_value_2

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun native_binary_files_preserve_nuls_and_utf8_paths() -> void or string {
    discover_root()?
    folder := "{root}/.build/builder-test-{pid()}-байты"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    path := "{folder}/имя с пробелом.bin"
    data := "\0\xff\x80\0abc"
    write(&path, data)?
    actual := read(&path)?
    assert(actual == data)
    names := list_dir(&folder)?
    assert(names.len == 1 && names[0] == "имя с пробелом.bin")
    atomic_write(&path, "changed\0")?
    next := read(&path)?
    assert(next == "changed\0")
    return ok
}

@test fun command_arguments_preserve_spaces_quotes_and_empty_values() -> void or string {
    args := shell_words("cc 'one two' \"three four\" empty= '' a\\ b")?
    assert(args.len == 6 && args[1] == "one two" && args[2] == "three four" && args[4] == "" && args[5] == "a b")
    switch result_value_3 in shell_words("cc 'unfinished") {
    case fail:
        e := result_value_3

    case ok:
        assert(false)
    }

    return ok
}

@test fun make_dependency_paths_are_not_shell_words() -> void or string {
    discover_root()?
    path := "{root}/.build/deps-{pid()}.d"
    defer {
        _ = remove(&path)
    }
    write(&path, "native.o: /tmp/header\\ with\\ spaces.h \\\n /tmp/it's.h /tmp/a$$b.h\n")?
    paths := make_deps(&path)?
    assert(paths.len == 3 && paths[0] == "/tmp/header with spaces.h" && paths[1] == "/tmp/it's.h" && paths[2] == "/tmp/a$b.h")
    return ok
}

@test fun kxz_hash_and_endianness_match_the_existing_format() -> void or string {
    assert(fnv64("") == 0xcbf29ce484222325)
    assert(fnv64("hello") == 0xa430d84680aabd0b)
    bytes: string
    put_le(*bytes, 0x0807060504030201, 8)
    assert(bytes.len == 8 && bytes[0] == 1 && bytes[7] == 8 && get_le(&bytes, 0, 8) == 0x0807060504030201)
    return ok
}

@test fun resources_use_the_existing_zip_codec_and_unicode_globs() -> void or string {
    assert(glob_segment("*.png", "иконка.png"))
    assert(glob_segment("?.png", "ё.png"))
    assert(!glob_segment("?.png", "ёж.png"))
    pattern := strings.split("**/*.png", "/")
    name := strings.split("a/b/иконка.png", "/")
    assert(glob_parts(*pattern, *name, 0, 0))
    when build.os == "windows" {
        assert(glob_segment("[A-C]ello?.PNG", "bELLO1.pNg"))
        assert(!glob_segment("[A-C]*.PNG", "DELTA.png"))
        assert(glob_segment("[!A-C]*.PNG", "DELTA.pNg"))
        mixed_pattern := strings.split("ASSETS/**/*.PNG", "/")
        mixed_name := strings.split("assets/ui/Icon.png", "/")
        assert(glob_parts(*mixed_pattern, *mixed_name, 0, 0))
    } else {
        assert(!glob_segment("Icon.PNG", "icon.png"))
    }
    encoded := alpha_png("\0\xff\x80\x40", 2, 2)
    assert(encoded.len > 50 && encoded[0] == 0x89 && get_le(&encoded, 12, 1) == u64('I'))
    return ok
}

@test fun native_processes_keep_argument_boundaries_and_exit_status() -> void or string {
    discover_root()?
    base := "{root}/.build/process-test-{pid()}"
    folder := "{base}/путь с пробелами"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&base)
    }
    binary := "{folder}/probe{suffix()}"
    compile := shell_words(env("CC", host_os() == "windows" ? "gcc" : "cc"))?
    compiled := "{base}/probe{suffix()}"
    append_more(*compile, {engine_file("tools/builder/testdata/argv.c"), "-o", (compiled).clone()})
    when build.os == "windows" {
        compile.push("-municode")
    }
    run(*compile, false)?
    copy(&compiled, &binary)?
    chmod(&binary)?
    set_env("KONTUR_BUILD_TEST_UTF8", "раз\\путь")?
    assert(env("KONTUR_BUILD_TEST_UTF8") == "раз\\путь")
    args: list[string] = { (binary).clone(), "one two", "a\"b", "folder\\", "", "раз"}
    _ = capture(*args, "{folder}/output.log")?
    bad: list[string] = { (binary).clone(), "--fail"}
    child := start(*bad)?
    assert(wait(child) == 37)
    forget(child)
    negative: list[string] = {binary, "--negative"}
    other := start(*negative)?
    expected := host_os() == "windows" ? 4294967295 : 255
    assert(wait(other, 2) == expected)
    forget(other)
    return ok
}

@test fun staging_never_deletes_source_assets_when_output_is_the_project() -> void or string {
    discover_root()?
    actual := root.clone()
    folder := "{root}/.build/source-guard-{pid()}"
    mkdir("{folder}/assets")?
    write("{folder}/assets/sentinel", "keep")?
    defer {
        _ = remove_tree(&folder)
    }
    root = (folder).clone()
    defer {
        root = actual
    }
    selected: list[string]
    switch stage_assets(*selected, &folder) {
    case ok:
        panic("staging unexpectedly accepted the source directory")
    case fail:
        assert(kind("{folder}/assets/sentinel") == 1)
    }
    return ok
}

@test fun manifest_window_platform_settings_and_when_flags_are_applied() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    text = strings.replace(&text, "max_fps = 0", "max_fps = 144")
    text = strings.replace(&text, "ui_zoom = 1.0", "ui_zoom = 1.5")
    text = strings.replace(&text, "gamepads = false", "gamepads = true")
    text = strings.replace(&text, "org.kontur.qet.kengine", "org.example.game")
    text = strings.replace(&text, "[defines]", "[defines]\ndemo = true\nquality = \"mobile\"\n")
    text = strings.replace(&text, "min_sdk = 29", "min_sdk = 26")
    data := manifest_parse(&text)?
    source := manifest_source(*data)
    assert(strings.contains(&source, "max_fps: 144") && strings.contains(&source, "ui_zoom: 1.5") && strings.contains(&source, "gamepads: true"))
    android := android_manifest(*data)
    assert(strings.contains(&android, "package=\"org.example.game\"") && strings.contains(&android, "android:minSdkVersion=\"26\""))
    assert(strings.contains(&android, "android:screenOrientation=\"fullUser\""))
    assert(strings.contains(&android, "orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|screenLayout|density|uiMode|navigation|touchscreen|locale|layoutDirection|fontScale|colorMode|mcc|mnc"))
    assert(strings.contains(&android, "application/pdf") && strings.contains(&android, "model/gltf-binary"))
    options = {target: "linux", defines: {"demo=false", "quality=desktop"}}
    flags := build_flags(*data)
    assert(contains_arg(*flags, "-Ddemo=false") && contains_arg(*flags, "-Dquality=desktop"))
    assert(!contains_arg(*flags, "-Ddemo=true") && !contains_arg(*flags, "-Dquality=mobile"))
    assert(apple_bundle_id("org.example.my-game") && !apple_bundle_id("org.example.my_game"))
    return ok
}

@test fun manifest_rejects_invalid_platform_settings_and_build_flags() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    for source in &list[string] {
        strings.replace(&text, "max_fps = 0", "max_fps = -1"),
        strings.replace(&text, "ui_zoom = 1.0", "ui_zoom = 0"),
        strings.replace(&text, "gamepads = false", "gamepads = 1"),
        strings.replace(&text, "min_sdk = 29", "min_sdk = 25"),
        strings.replace(&text, "target_sdk = 35", "target_sdk = 28"),
        strings.replace(&text, "icon_192.png", "../secret.png"),
        strings.replace(&text, "org.kontur.qet.kengine", "bad/id"),
        strings.replace(&text, "[defines]", "[defines]\nrenderer = \"webgpu\""),
        strings.replace(&text, "[defines]", "[defines]\ndebug = true"),
        strings.replace(&text, "[defines]", "[defines]\nhotreload = true"),
        strings.replace(&text, "[defines]", "[defines]\nflag = [1]"),
        strings.replace(&text, "[defines]", "[defines]\ncount = 123")
    } {
        switch result_value_4 in manifest_parse(source) {
        case fail:
            failure := result_value_4

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun renderer_chains_preserve_order_and_manifest_source() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    defaults := manifest_parse(&original)?
    assert(defaults.renderer_chains["windows"] == "d3d12,d3d11,gl,gl2")
    assert(defaults.renderer_chains["android"] == "vulkan,gles,gles2")
    assert(defaults.renderer_chains["linux"] == "vulkan,gl,gl2")
    text := strings.replace(&original, "windows = \"native\"", "windows = [\"gl2\", \"d3d11\", \"gl\"]")
    text = strings.replace(&text, "android = \"native\"", "android = [\"gles2\", \"vulkan\"]")
    text = strings.replace(&text, "linux = \"native\"", "linux = [\"gl\"]")
    data := manifest_parse(&text)?
    assert(data.renderers["windows"] == "native" && data.renderer_chains["windows"] == "gl2,d3d11,gl")
    assert(data.renderers["android"] == "native" && data.renderer_chains["android"] == "gles2,vulkan")
    assert(data.renderers["linux"] == "gl" && data.renderer_chains["linux"] == "gl")
    assert(manifest_source(*data) == manifest_source(*defaults))
    gles := manifest_parse(strings.replace(&original, "linux = \"native\"", "linux = [\"gles\", \"gles2\"]"))?
    assert(gles.renderers["linux"] == "gles" && gles.renderer_chains["linux"] == "gles,gles2")
    return ok
}

@test fun renderer_chains_reject_invalid_and_unsupported_values() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    for value in &list[string] {
        "[]", "[\"gl\", \"gl\"]", "[\"native\"]", "[1]", "true", "[\"d3d11\"]", "[\"vulkan\", \"gles\"]", "[\"gles2\", \"gles\"]"
    } {
        switch result_value_5 in manifest_parse(strings.replace(&text, "linux = \"native\"", "linux = {value}")) {
        case fail:
            failure := result_value_5

        case ok:
            assert(false)
        }
    }
    for source in &list[string] {
        strings.replace(&text, "windows = \"native\"", "windows = [\"vulkan\"]"),
        strings.replace(&text, "android = \"native\"", "android = [\"gl\"]"),
        "{text}\nrenderer_chain = \"gl\"", "{text}\nrenderer_gl = true"
    } {
        switch result_value_6 in manifest_parse(source) {
        case fail:
            failure := result_value_6

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun renderer_cli_presets_replace_manifest_and_emit_exact_membership() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    data := manifest_parse(strings.replace(&text, "windows = \"native\"", "windows = [\"gl2\", \"d3d11\"]"))?
    selected := selected_renderer(*data, "windows", "")?
    assert(selected.selector == "native" && selected.chain == "gl2,d3d11")
    gl := selected_renderer(*data, "windows", "gl")?
    assert(gl.selector == "gl" && gl.chain == "gl,gl2")
    automatic := selected_renderer(*data, "windows", "native")?
    assert(automatic.chain == "d3d12,d3d11,gl,gl2")
    d3d := selected_renderer(*data, "windows", "d3d11")?
    assert(d3d.chain == "d3d11")
    flags := renderer_flags(selected.chain)
    assert(flags.len == renderer_ids().len + 1 && contains_arg(*flags, "-Drenderer_chain=gl2,d3d11"))
    assert(contains_arg(*flags, "-Drenderer_gl2=true") && contains_arg(*flags, "-Drenderer_d3d11=true"))
    assert(contains_arg(*flags, "-Drenderer_gl=false") && contains_arg(*flags, "-Drenderer_d3d12=false"))
    assert(!renderer_has("gles2,d3d11", "gles") && !renderer_has("gl2", "gl"))
    web := renderer_preset("web", "webgl2")?
    assert(web.selector == "webgl2" && web.chain == "webgl2,webgl1")
    exact := manifest_parse(strings.replace(&text, "web = \"webgl2\"", "web = [\"webgl2\"]"))?
    assert(exact.renderers["web"] == "webgl2" && exact.renderer_chains["web"] == "webgl2")
    return ok
}

@test fun android_features_follow_lowest_fallback_and_cli_override() -> void or string {
    discover_root()?
    text := read(engine_file("tools/builder/testdata/game.manifest"))?
    data := manifest_parse(&text)?
    options = {}
    source := android_manifest(*data)
    assert(strings.contains(&source, "glEsVersion=\"0x00020000\"") && !strings.contains(&source, "glEsVersion=\"0x00030000\""))
    assert(strings.contains(&source, "vulkan.version\" android:version=\"4194304\" android:required=\"false\""))
    options = {target: "android", renderer_chain: "gles"}
    source = android_manifest(*data)
    assert(strings.contains(&source, "0x00030000") && !strings.contains(&source, "vulkan.version"))
    options.renderer_chain = "vulkan"
    source = android_manifest(*data)
    assert(!strings.contains(&source, "glEsVersion") && strings.contains(&source, "vulkan.version"))
    options = {}
    return ok
}

@test fun performance_manifest_validates_and_wires_default_and_explicit_settings() -> void or string {
    defaults := manifest_parse(game_document("")?)?
    assert(defaults.performance.texture_budget_mib == 128 && defaults.performance.min_render_scale == 1)
    assert(defaults.performance.thermal_fps == 0 && !defaults.performance.prewarm_shaders)
    data := game_module("performance.texture_budget_mib = 64\nperformance.min_render_scale = 0.75\nperformance.thermal_fps = 30\nperformance.prewarm_shaders = true\nwindow.max_fps = 90\n")?
    assert(strings.contains(&data, "texture_budget_mib: 64") && strings.contains(&data, "min_render_scale: 0.75"))
    assert(strings.contains(&data, "thermal_fps: 30") && strings.contains(&data, "prewarm_shaders: true"))
    for bad in &list[string]{
        "texture_budget_mib = 2048", "texture_budget_mib = 0", "min_render_scale = 0.49", "min_render_scale = 1.1",
        "thermal_fps = -1", "thermal_fps = 241", "prewarm_shaders = 1", "min_render_scale = 0.75\nwindow.max_fps = 400"
    } {
        switch game_module("performance.{bad}\n") {
        case ok:
            assert(false)
        case fail:
        }
    }
    return ok
}
