package builder

import "std:strings"
import "std:os"
import "std:temp"
import "std:json"
import native "./host/native.h"

// A root main.k and an explicitly selected entry always win over an
// optional scripts/ subtree. The latter shares its parent's assets/vendor.
game_entry: string

fun game_directory() -> string {
    if game_entry == "" {
        return "{root}/scripts"
    }
    return os.path_dir(game_entry).clone()
}

fun game_root(path: &string) -> string {
    folder := os.path_dir(path)
    return (os.path_base(folder) == "scripts" ? os.path_dir(folder) : folder).clone()
}

fun game_literal(path: &string) -> string or string {
    unsafe {
        data := native.kb_game_settings(temp.cstr(path))
        if data == {} {
            return fail "{path}: invalid engine:config"
        }
        return ok string(data).clone()
    }
}

fun game_entry_at(folder: &string) -> string or string {
    path := "{folder}/main.k"
    if kind(&path) != 1 {
        path = "{folder}/scripts/main.k"
    }
    if kind(&path) == 1 && game_literal(&path)? != "" {
        return ok path
    }
    return ok ""
}

// Feed both input forms into the same validator. Distinguish omitted fields
// from explicit false, zero or an empty list. No project files are generated.
fun game_document(literal: &string) -> string or string {
    fields := parse_toml(literal)?
    if fields.has("project.source") {
        if fields.len != 2 || !fields.has("project.target") {
            return fail "a build profile takes only project.source and project.target"
        }
        source := manifest_text(*fields, "project.source")?
        target := manifest_text(*fields, "project.target")?
        if os.path_base(&source) != "main.k" {
            return fail "project.source must name a main.k with engine:config"
        }
        supported := platforms()
        if target != "aab" && !contains_arg(*supported, &target) {
            return fail "invalid profile target {target}"
        }
        return ok "profile.manifest = {json.encode(source)}\nprofile.target = {json.encode(target)}\n"
    }
    text: string
    for line in &strings.split(literal, "\n") {
        key_end := strings.index(line, " = ") or -1
        if key_end <= 0 {
            continue
        }
        key := line[0..key_end]
        if key == "game.defines" {
            for entry in &manifest_strings(*fields, key)? {
                at := strings.index(entry, "=") or -1
                if at <= 0 || !identifier(entry[0..at]) {
                    return fail "defines: expected name=value"
                }
                value := entry[at + 1..entry.len]
                text.push("defines.{entry[0..at]} = {value == "true" || value == "false" ? value : json.encode(value)}\n")
            }
        } else if strings.starts(key, "renderers.") && fields[key].atom.kind == AtomKind.Array && fields[key].items.len == 1 {
            names := manifest_strings(*fields, key)?
            text.push("{key} = {json.encode(names[0])}\n")
        } else {
            text.push("{line}\n")
        }
    }
    w := fields.has("window.width") ? (manifest_integer(*fields, "window.width", 1, 32768)?) : 1280
    h := fields.has("window.height") ? (manifest_integer(*fields, "window.height", 1, 32768)?) : 720
    defaults: list[string] = {
        "game.title = \"Kontur\"", "game.version = \"1.0.0\"", "game.version_code = 1",
        "window.width = {w}", "window.height = {h}", "window.screen_width = {w}", "window.screen_height = {h}",
        "window.clear = [0, 0, 0, 1]", "window.event_driven = false", "window.round_scale = false",
        "window.fps_counter = false", "window.profiler = false", "window.max_fps = 60", "window.fixed_dt = 0",
        "window.ui_zoom = 1", "window.native_ui = false", "window.gamepads = false",
        "performance.texture_budget_mib = 128", "performance.min_render_scale = 1",
        "performance.thermal_fps = 0", "performance.prewarm_shaders = false",
        "resources.upload_bytes = 4194304", "resources.uploads = 1", "resources.upload_ms = 2",
        "assets.include = []", "android.application_id = \"local.kontur.app\"", "android.min_sdk = 26",
        "android.target_sdk = 35", "android.icon = \"\"", "android.opens = []", "android.libs = []",
        "android.default_permissions = false", "apple.bundle_id = \"local.kontur.app\"",
        "renderers.linux = \"gl\"", "renderers.windows = \"gl\"", "renderers.android = \"gles\"",
        "renderers.macos = \"metal\"", "renderers.ios = \"metal\"", "renderers.web = \"webgl2\""
    }
    for target in &platforms() {
        defaults.push("optimize.{target} = \"size\"")
    }
    for line in &defaults {
        end := strings.index(line, " ") or line.len
        if !fields.has(line[0..end]) {
            text.push("{line}\n")
        }
    }
    return ok text
}

// When a game is imported by a test or a tool, its own resolved settings
// still belong to that package. Use the same validator as the project driver.
pub fun game_module(literal: &string) -> string or string {
    data := manifest_parse(game_document(literal)?)?
    return ok manifest_code(*data, true)
}

fun read_config(path: &string) -> string or string {
    if os.path_base(path) != "main.k" {
        return read(path)
    }
    literal := game_literal(path)?
    if literal == "" {
        return fail "{path}: expected import \"engine:config\""
    }
    return game_document(&literal)
}

// The dispatch pass also parses legacy overrides and profiles, before
// manifest_load runs. Keep the selected file in early syntax diagnostics.
fun project_values(path: &string) -> map[string, Value] or string {
    text := read_config(path)?
    switch values in parse_toml(&text) {
    case ok:
        return ok values
    case fail:
        return fail "{path}: {values}"
    }
}

// Keep diagnostics, IR, generated C and tests on the same package graph as
// build. The child retains the original working directory and stdout format.
fun game_inspect(verb: &string, words, arguments: *list[string]) -> void or string {
    options = {target: words[1].clone(), compiler: default_compiler(), manifest: default_manifest()}
    flags: list[string]
    i := 2
    for i < words.len {
        flag := words[i].clone()
        i += 1
        if flag == "--renderer" || flag == "--manifest" {
            if i == words.len {
                return fail "missing value after {flag}"
            }
            if flag == "--renderer" {
                options.renderer = words[i].clone()
            } else {
                options.manifest = absolute(words[i])
            }
            i += 1
        } else if strings.starts(&flag, "-Drenderer=") {
            options.renderer = flag["-Drenderer=".len..].clone()
        } else if strings.starts(&flag, "-D") && flag.len > 2 {
            options.defines.push(flag[2..flag.len].clone())
        } else {
            flags.push(flag)
        }
    }
    data := manifest_load(options.manifest)?
    renderer: RendererChoice
    if verb == "test" && options.target == "linux" && options.renderer == "noop" {
        renderer = {selector: "noop", chain: "noop"}
    } else {
        renderer = selected_renderer(*data, options.target, options.renderer)?
    }
    options.renderer = renderer.selector.clone()
    options.renderer_chain = renderer.chain.clone()
    fonts()?
    prepare_project_config(*data)?
    setup_shaders()?
    process_directory = real(".")
    command: list[string] = {executable.clone(), verb.clone(), game_directory(), "--os", options.target.clone(), "-Drenderer={options.renderer}"}
    append_more(*command, build_defines(*data))
    append_more(*command, renderer_flags(options.renderer_chain))
    append_more(*command, &flags)
    if arguments.len != 0 {
        command.push("--")
        append_more(*command, arguments)
    }
    return run(*command, false)
}
