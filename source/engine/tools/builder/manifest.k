package builder

import "std:appclient"
import "std:strings"
import "std:json"

struct Window {
    width, height, screen_width, screen_height, max_fps: int
    fixed_dt, ui_zoom: f64
    clear: list[f64]
    event_driven, round_scale, fps_counter, profiler, gamepads, native_ui: bool
}

struct NetworkConfig {
    tls, server, client: string
}

struct AudioConfig {
    web: string
}

struct EffectConfig {
    include: list[string]
    max_batches, passes: int
}

struct PerformanceConfig {
    min_render_scale: f64
    texture_budget_mib, thermal_fps: int
    prewarm_shaders: bool
}

struct ResourceConfig {
    upload_bytes, uploads: int
    upload_ms: f64
    late: list[string]
}

struct Android {
    application_id, icon, orientation, signing_certificate_sha256, manifest_overlay, theme: string
    keystore, key_alias: string
    min_sdk, target_sdk: int
    opens, libs, extra_permissions, native_files, manifest_body, manifest_overlay_xml: list[string]
    back_navigation, omit_default_permissions, store_main_library, show_system_bars, full_lto, pack_runtime: bool
}

struct WebConfig {
    short_name, description, display, orientation, theme_color, background_color, icon: string
}

struct Manifest {
    title, version, bundle_id, output_name: string
    web: WebConfig
    version_code: int
    scripts, script_order, assets: list[string]
    scripts_auto: bool
    window: Window
    store: StoreConfig
    server: ServerConfig
    atlas: AtlasConfig
    network: NetworkConfig
    audio: AudioConfig
    effects: EffectConfig
    resources: ResourceConfig
    performance: PerformanceConfig
    android: Android
    renderers, renderer_chains, optimize, defines: map[string, string]
}

fun platforms() -> list[string] {
    return {
        "linux", "web", "android", "windows", "macos", "ios"
    }
}

fun supported(target, renderer: &string) -> bool {
    choices := target == "linux" ? "gl gl2 gles gles2 vulkan native" : target == "web" ? "webgl1 webgl2 webgpu" : target == "android" ? "gles gles2 vulkan native" : target == "windows" ? "native d3d11 d3d12 gl gl2" : "native metal"
    for value in &strings.fields(choices) {
        if value == renderer {
            return true
        }
    }
    return false
}

fun identifier(name: &string) -> bool {
    if name == "" || (name[0] >= '0' && name[0] <= '9') {
        return false
    }
    for i in 0..name.len {
        if !bare_key(name[i]) || name[i] == '-' {
            return false
        }
    }
    return true
}

fun android_sha256_valid(value: &string) -> bool {
    if value.len != 64 {
        return false
    }
    for c in &value {
        if !(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f') && !(c >= 'A' && c <= 'F') {
            return false
        }
    }
    return true
}

fun android_theme_valid(value: &string) -> bool {
    if value == "" {
        return true
    }
    prefix := strings.starts(value, "@android:style/") ? "@android:style/" : "@style/"
    if !strings.starts(value, prefix) || value.len == prefix.len {
        return false
    }
    for c in &value[prefix.len..] {
        if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '.') {
            return false
        }
    }
    return true
}

fun android_orientation_valid(value: &string) -> bool {
    for allowed in &strings.fields("unspecified behind landscape portrait user sensor nosensor sensorLandscape sensorPortrait reverseLandscape reversePortrait fullSensor userLandscape userPortrait fullUser locked") {
        if value == allowed {
            return true
        }
    }
    return false
}

fun android_overlay_path_valid(value: &string) -> bool {
    if value == "" {
        return true
    }
    if !strings.ends(value, ".xml") || strings.starts(value, "/") || strings.contains(value, "\\") || strings.contains(value, ":") {
        return false
    }
    for c in &value {
        if c < 32 || c == '*' || c == '?' {
            return false
        }
    }
    for part in &strings.split(value, "/") {
        if part == "" || part == "." || part == ".." {
            return false
        }
    }
    return true
}

fun version_valid(text: &string) -> bool {
    i := 0
    groups := 0
    for {
        start := i
        for i < text.len && text[i] >= '0' && text[i] <= '9' {
            i += 1
        }
        if start == i {
            return false
        }
        groups += 1
        if i == text.len || text[i] != '.' {
            break
        }
        i += 1
    }
    if groups < 2 || groups > 4 {
        return false
    }
    if i == text.len {
        return true
    }
    if text[i] != '-' && text[i] != '+' {
        return false
    }
    i += 1
    if i == text.len {
        return false
    }
    for i < text.len {
        if (!bare_key(text[i]) && text[i] != '.') || text[i] == '_' {
            return false
        }
        i += 1
    }
    return true
}

fun manifest_value(values: *map[string, Value], key: &string, expected: &AtomKind) -> Atom or string {
    if !values.has(key) {
        return fail "missing {key}"
    }
    value := &values[key]
    if value.atom.kind != expected {
        return fail "{key}: wrong value type"
    }
    return ok (value.atom).clone()
}

fun manifest_text(values: *map[string, Value], key: &string) -> string or string {
    a := manifest_value(*values, key, AtomKind.Text)?
    return ok (a.text).clone()
}

fun manifest_integer(values: *map[string, Value], key: &string, low, high: int) -> int or string {
    a := manifest_value(*values, key, AtomKind.Integer)?
    if a.integer < low || a.integer > high {
        return fail "{key}: expected {low}..{high}"
    }
    return ok a.integer
}

fun manifest_bool(values: *map[string, Value], key: &string) -> bool or string {
    a := manifest_value(*values, key, AtomKind.Boolean)?
    return ok a.boolean
}

fun manifest_number(values: *map[string, Value], key: &string, low, high: f64) -> f64 or string {
    if !values.has(key) {
        return fail "missing {key}"
    }
    a := &values[key].atom
    if (a.kind != AtomKind.Integer && a.kind != AtomKind.Float) || !(a.number >= low && a.number <= high) {
        return fail "{key}: expected {low}..{high}"
    }
    return ok a.number
}

fun application_id(text: &string) -> bool {
    parts := strings.split(text, ".")
    if parts.len < 2 || text.len > 255 {
        return false
    }
    for part in &parts {
        if !identifier(part) {
            return false
        }
        if !(part[0] >= 'a' && part[0] <= 'z') && !(part[0] >= 'A' && part[0] <= 'Z') {
            return false
        }
    }
    return true
}

fun apple_bundle_id(text: &string) -> bool {
    parts := strings.split(text, ".")
    if parts.len < 2 || text.len > 255 {
        return false
    }
    for part in &parts {
        if part.len == 0 {
            return false
        }
        for c in &part {
            if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-') {
                return false
            }
        }
    }
    return true
}

fun manifest_strings(values: *map[string, Value], key: &string) -> list[string] or string {
    _ = manifest_value(*values, key, AtomKind.Array)?
    out: list[string]
    for item in &values[key].items {
        if item.kind != AtomKind.Text {
            return fail "{key}: expected an array of strings"
        }
        out.push((item.text).clone())
    }
    return ok out
}

fun manifest_script_names(values: *map[string, Value], key: &string, minimum: int) -> list[string] or string {
    names := manifest_strings(*values, key)?
    if names.len < minimum || names.len > 256 {
        return fail "{key}: expected {minimum}..256 names"
    }
    seen: map[string, bool]
    for name in &names {
        if !identifier(name) || seen.has(name) {
            return fail "{key}: invalid or duplicate name «{name}»"
        }
        seen[name] = true
    }
    return ok names
}

// Only these identifiers can reach generated Kontur source.
fun effect_kind(name: &string) -> string {
    switch name {
    case "flash":
        return "Flash"
    case "outline":
        return "Outline"
    case "gray":
        return "Gray"
    case "dissolve":
        return "Dissolve"
    case "wave":
        return "Wave"
    case "sway":
        return "Sway"
    case "grade":
        return "Grade"
    case "blur":
        return "Blur"
    case "sharp":
        return "Sharp"
    }
    return ""
}

fun effects_parse(values: *map[string, Value]) -> EffectConfig or string {
    out: EffectConfig = {max_batches: 512, passes: 1}
    if values.has("effects.include") {
        out.include = manifest_strings(*values, "effects.include")?
        seen: map[string, bool]
        for name in &out.include {
            if effect_kind(name) == "" || seen.has(name) {
                return fail "effects.include: invalid or duplicate effect «{name}»"
            }
            seen[name] = true
        }
    }
    if out.include.len > 0 {
        out.passes = 8
    }
    if values.has("effects.max_batches") {
        out.max_batches = manifest_integer(*values, "effects.max_batches", 1, 8192)?
    }
    if values.has("effects.passes") {
        out.passes = manifest_integer(*values, "effects.passes", 1, 64)?
    }
    return ok out
}

fun optional_manifest_text(values: *map[string, Value], key: &string, fallback: &string = "") -> string or string {
    return ok (values.has(key) ? (manifest_text(*values, key)?) : fallback.clone())
}

fun project_output_name(values: *map[string, Value]) -> string or string {
    name := optional_manifest_text(*values, "project.output_name")?
    for byte in &name {
        if byte > 127 || !bare_key(u8(byte)) {
            return fail "project.output_name: expected a file name using letters, digits, underscores or hyphens"
        }
    }
    if strings.starts(&name, "-") {
        return fail "project.output_name cannot begin with '-'"
    }
    return ok name
}

fun artifact_stem(name: &string) -> string = name == "" ? "qet".clone() : name.clone()

fun artifact_bundle(name: &string) -> string = name == "" ? "Kontur.app".clone() : ("{name}.app").clone()

fun web_config(values: *map[string, Value]) -> WebConfig or string {
    out := WebConfig{
        short_name: optional_manifest_text(*values, "web.short_name")?,
        description: optional_manifest_text(*values, "web.description")?,
        display: optional_manifest_text(*values, "web.display", "standalone")?,
        orientation: optional_manifest_text(*values, "web.orientation", "any")?,
        theme_color: optional_manifest_text(*values, "web.theme_color")?,
        background_color: optional_manifest_text(*values, "web.background_color")?,
        icon: optional_manifest_text(*values, "web.icon")?
    }
    if out.icon != "" && (!safe_asset_pattern(out.icon) || strings.contains(out.icon, "/") || !strings.ends(out.icon, ".svg")) {
        return fail "web.icon must name an SVG in platform/web"
    }
    return ok out
}

fun manifest_parse(text: &string) -> Manifest or string {
    values := parse_toml(text)?
    required: list[string] = {"game.title", "game.version", "game.version_code", "window.width", "window.height", "window.screen_width", "window.screen_height", "window.clear", "window.event_driven", "window.round_scale", "window.fps_counter", "window.profiler", "window.max_fps", "window.fixed_dt", "window.ui_zoom", "window.gamepads", "window.native_ui", "android.application_id", "android.min_sdk", "android.target_sdk", "android.icon", "android.opens", "apple.bundle_id", "assets.include"}
    for target in &platforms() {
        required.push("renderers.{target}")
        required.push("optimize.{target}")
    }
    allowed: map[string, bool]
    allowed["project.custom_targets"] = true
    allowed["project.engine"] = true
    allowed["project.target"] = true
    allowed["project.recipe"] = true
    for key in &list[string] {
        "project.arch", "project.output_name", "android.keystore", "android.key_alias", "android.manifest_body",
        "android.manifest_overlay_xml", "web.short_name", "web.description", "web.display", "web.orientation",
        "web.theme_color", "web.background_color", "web.icon"
    } {
        allowed[key] = true
    }
    for key in &required {
        allowed[key] = true
    }
    for key in &store_keys() {
        allowed[key] = true
    }
    for key in &server_manifest_keys() {
        allowed[key] = true
    }
    for key in &list[string] {
        "game.scripts", "game.script_order", "assets.atlas.enabled", "assets.atlas.source", "assets.atlas.output", "assets.atlas.max_size", "assets.atlas.padding", "assets.atlas.colors", "assets.late", "network.tls", "network.server", "network.client", "audio.web", "resources.upload_bytes", "resources.uploads", "resources.upload_ms",
        "performance.texture_budget_mib", "performance.min_render_scale", "performance.thermal_fps", "performance.prewarm_shaders",
        "effects.include", "effects.max_batches", "effects.passes", "android.orientation", "android.default_permissions", "android.extra_permissions", "android.signing_certificate_sha256", "android.libs", "android.manifest_overlay", "android.native_files", "android.theme", "android.back_navigation", "android.store_main_library", "android.show_system_bars", "android.pack_runtime", "android.full_lto"
    } {allowed[key] = true}
    for key, _ in &values {
        if !allowed.has(key) && !strings.starts(key, "defines.") && !strings.starts(key, "commands.") {
            return fail "manifest: unknown key {key}"
        }
    }
    for key in &required {
        if !values.has(key) {
            return fail "manifest: missing {key}"
        }
    }
    out: Manifest
    out.store = store_parse(*values)?
    out.server = server_parse(*values)?
    out.atlas = atlas_parse(*values)?
    out.effects = effects_parse(*values)?
    out.network.tls = values.has("network.tls") ? (manifest_text(*values, "network.tls")?) : "auto"
    if out.network.tls != "auto" && out.network.tls != "bundled" && out.network.tls != "none" {
        return fail "network.tls: auto, bundled or none"
    }
    out.audio.web = values.has("audio.web") ? (manifest_text(*values, "audio.web")?) : "mixer"
    if out.audio.web != "mixer" && out.audio.web != "browser" {
        return fail "audio.web: mixer or browser"
    }
    out.resources.upload_bytes = values.has("resources.upload_bytes") ? (manifest_integer(*values, "resources.upload_bytes", 1, 268435456)?) : 4194304
    out.resources.uploads = values.has("resources.uploads") ? (manifest_integer(*values, "resources.uploads", 1, 1024)?) : 1
    out.resources.upload_ms = values.has("resources.upload_ms") ? (manifest_number(*values, "resources.upload_ms", 0.01, 1000)?) : 2
    if values.has("assets.late") {
        out.resources.late = manifest_strings(*values, "assets.late")?
    }
    out.title = manifest_text(*values, "game.title")?
    out.version = manifest_text(*values, "game.version")?
    for label in &list[string] {
        (out.title).clone(), (out.version).clone()
    } {
        if strings.trim(label) == "" {
            return fail "game title/version must be nonempty"
        }
        for i in 0..label.len {
            if label[i] < 32 {
                return fail "game title/version must be single-line"
            }
        }
    }
    if !version_valid(out.version) {
        return fail "game.version: expected a dotted numeric version"
    }
    out.version_code = manifest_integer(*values, "game.version_code", 1, 2100000000)?
    out.output_name = project_output_name(*values)?
    out.web = web_config(*values)?
    out.scripts_auto = !values.has("game.scripts")
    if values.has("game.scripts") {
        if values["game.scripts"].atom.kind == AtomKind.Text {
            mode := manifest_text(*values, "game.scripts")?
            if mode != "auto" {
                return fail "game.scripts: expected auto or an array of factory names"
            }
            out.scripts_auto = true
        } else {
            out.scripts = manifest_script_names(*values, "game.scripts", 1)?
        }
    }
    if values.has("game.script_order") {
        if !out.scripts_auto {
            return fail "game.script_order: only available with automatic scripts"
        }
        out.script_order = manifest_script_names(*values, "game.script_order", 0)?
    }
    out.window.width = manifest_integer(*values, "window.width", 1, 32768)?
    out.window.height = manifest_integer(*values, "window.height", 1, 32768)?
    out.window.screen_width = manifest_integer(*values, "window.screen_width", 1, 32768)?
    out.window.screen_height = manifest_integer(*values, "window.screen_height", 1, 32768)?
    out.window.event_driven = manifest_bool(*values, "window.event_driven")?
    out.window.round_scale = manifest_bool(*values, "window.round_scale")?
    out.window.fps_counter = manifest_bool(*values, "window.fps_counter")?
    out.window.profiler = manifest_bool(*values, "window.profiler")?
    out.window.max_fps = manifest_integer(*values, "window.max_fps", 0, 1000)?
    out.performance.texture_budget_mib = values.has("performance.texture_budget_mib") ? (manifest_integer(*values, "performance.texture_budget_mib", 1, 2047)?) : 128
    out.performance.min_render_scale = values.has("performance.min_render_scale") ? (manifest_number(*values, "performance.min_render_scale", 0.5, 1)?) : 1
    out.performance.thermal_fps = values.has("performance.thermal_fps") ? (manifest_integer(*values, "performance.thermal_fps", 0, 240)?) : 0
    out.performance.prewarm_shaders = values.has("performance.prewarm_shaders") && (manifest_bool(*values, "performance.prewarm_shaders")?)
    if out.performance.min_render_scale < 1 && out.window.max_fps != 0 && (out.window.max_fps < 15 || out.window.max_fps > 240) {
        return fail "performance.min_render_scale: automatic scaling requires window.max_fps = 0 or 15..240"
    }
    out.window.fixed_dt = manifest_number(*values, "window.fixed_dt", 0, 1)?
    out.window.ui_zoom = manifest_number(*values, "window.ui_zoom", 0.5, 4)?
    out.window.gamepads = manifest_bool(*values, "window.gamepads")?
    out.window.native_ui = manifest_bool(*values, "window.native_ui")?
    out.android.application_id = manifest_text(*values, "android.application_id")?
    out.network.client = values.has("network.client") ? (manifest_text(*values, "network.client")?) : out.android.application_id.clone()
    if !appclient.valid_id(out.network.client) {
        return fail "network.client: expected an application identifier"
    }
    if values.has("network.server") {
        address := manifest_text(*values, "network.server")?
        out.network.server = appclient.endpoint(&address)
        if address != "" && out.network.server == "" {
            return fail "network.server: expected HTTPS without credentials, query or fragment (HTTP allowed on loopback)"
        }
    }
    out.bundle_id = manifest_text(*values, "apple.bundle_id")?
    if !application_id(out.android.application_id) || !apple_bundle_id(out.bundle_id) {
        return fail "application_id/bundle_id: expected dot-separated identifiers"
    }
    minimum := 26
    if values.has("project.custom_targets") {
        custom := manifest_strings(*values, "project.custom_targets")?
        if contains_arg(*custom, "android") {
            minimum = 21
        }
    }
    out.android.min_sdk = manifest_integer(*values, "android.min_sdk", minimum, 99)?
    out.android.target_sdk = manifest_integer(*values, "android.target_sdk", out.android.min_sdk, 99)?
    out.android.back_navigation = values.has("android.back_navigation") && (manifest_bool(*values, "android.back_navigation")?)
    out.android.show_system_bars = values.has("android.show_system_bars") && (manifest_bool(*values, "android.show_system_bars")?)
    out.android.full_lto = values.has("android.full_lto") && (manifest_bool(*values, "android.full_lto")?)
    out.android.pack_runtime = values.has("android.pack_runtime") && (manifest_bool(*values, "android.pack_runtime")?)
    out.android.store_main_library = values.has("android.store_main_library") && (manifest_bool(*values, "android.store_main_library")?)
    out.android.icon = manifest_text(*values, "android.icon")?
    if out.android.icon != "" && (!strings.ends(out.android.icon, ".png") || strings.starts(out.android.icon, "/") || strings.contains(out.android.icon, "\\") || strings.contains(out.android.icon, ":")) {
        return fail "android.icon: expected an empty value or a relative PNG path inside assets"
    }
    for part in &strings.split(out.android.icon, "/") {
        if part == ".." {
            return fail "android.icon: parent traversal"
        }
    }
    out.android.opens = manifest_strings(*values, "android.opens")?
    out.android.theme = values.has("android.theme") ? (manifest_text(*values, "android.theme")?) : ""
    if !android_theme_valid(out.android.theme) {
        return fail "android.theme: expected an empty value or a style resource such as @android:style/Theme.Black.NoTitleBar.Fullscreen"
    }
    out.android.orientation = values.has("android.orientation") ? (manifest_text(*values, "android.orientation")?) : "fullUser"
    if !android_orientation_valid(out.android.orientation) {
        return fail "android.orientation: expected an Android screen orientation such as fullUser or sensorLandscape"
    }
    out.android.signing_certificate_sha256 = values.has("android.signing_certificate_sha256") ? (manifest_text(*values, "android.signing_certificate_sha256")?) : ""
    if out.android.signing_certificate_sha256 != "" && !android_sha256_valid(out.android.signing_certificate_sha256) {
        return fail "android.signing_certificate_sha256: expected an empty value or 64 hexadecimal digits"
    }
    out.android.signing_certificate_sha256 = strings.to_lower(out.android.signing_certificate_sha256)
    out.android.manifest_overlay = values.has("android.manifest_overlay") ? (manifest_text(*values, "android.manifest_overlay")?) : ""
    if !android_overlay_path_valid(out.android.manifest_overlay) {
        return fail "android.manifest_overlay: expected an empty value or a relative XML path without parent traversal"
    }
    if values.has("android.default_permissions") {
        out.android.omit_default_permissions = !(manifest_bool(*values, "android.default_permissions")?)
    }
    out.android.keystore = optional_manifest_text(*values, "android.keystore")?
    out.android.key_alias = optional_manifest_text(*values, "android.key_alias")?
    if out.android.keystore != "" && !safe_asset_pattern(out.android.keystore) {
        return fail "android.keystore: expected a path relative to the project"
    }
    if values.has("android.manifest_body") {
        out.android.manifest_body = manifest_strings(*values, "android.manifest_body")?
        if out.android.manifest_body.len == 0 {
            return fail "android.manifest_body must contain an application declaration"
        }
    }
    if values.has("android.manifest_overlay_xml") {
        out.android.manifest_overlay_xml = manifest_strings(*values, "android.manifest_overlay_xml")?
        if out.android.manifest_overlay != "" {
            return fail "choose one Android manifest overlay"
        }
    }
    if values.has("android.extra_permissions") {
        out.android.extra_permissions = manifest_strings(*values, "android.extra_permissions")?
    }
    permissions: map[string, bool]
    for permission in &out.android.extra_permissions {
        if !application_id(permission) || permissions.has(permission) {
            return fail "android.extra_permissions: expected unique dot-separated permission names"
        }
        permissions[permission.clone()] = true
    }
    out.android.libs = values.has("android.libs") ? (manifest_strings(*values, "android.libs")?) : list[string]{"cad", "pdfium"}
    if values.has("android.native_files") {
        out.android.native_files = manifest_strings(*values, "android.native_files")?
    }
    native_names: map[string, bool]
    for source in &out.android.native_files {
        relative := android_native_relative(source, "arm64")?
        _ = android_native_relative(source, "x64")?
        if native_names.has(relative) {
            return fail "android.native_files: duplicate source path"
        }
        native_names[relative.clone()] = true
    }
    libraries: map[string, bool]
    for library in &out.android.libs {
        if (library != "cad" && library != "pdfium" && library != "mupdf") || libraries.has(library) {
            return fail "android.libs: expected unique names from cad, pdfium and mupdf"
        }
        libraries[library.clone()] = true
    }
    for ext in &out.android.opens {
        if !android_extension_valid(ext) {
            return fail "android.opens: expected file extensions without a dot"
        }
    }
    for key, value in &values {
        if !strings.starts(key, "defines.") {
            continue
        }
        name := key[8..key.len]
        if !identifier(name) || renderer_reserved(name) || name == "debug" || name == "os" || name == "arch" || name == "hotreload" {
            return fail "{key}: invalid or reserved build flag"
        }
        if value.atom.kind == AtomKind.Text {
            for c in &value.atom.text {
                if c < 32 {
                    return fail "{key}: build flags must be single-line"
                }
            }
            if value.atom.text == "true" || value.atom.text == "false" {
                return fail "{key}: use a boolean without quotes for true/false"
            }
            out.defines[name] = (value.atom.text).clone()
        } else if value.atom.kind == AtomKind.Boolean {
            out.defines[name] = "{value.atom.boolean}"
        } else {
            return fail "{key}: expected a string or boolean, as in when build.<flag>"
        }
    }
    _ = manifest_value(*values, "window.clear", AtomKind.Array)?
    clear := &values["window.clear"].items
    if clear.len != 4 {
        return fail "window.clear: expected four numbers in 0..1"
    }
    for item in &clear {
        if (item.kind != AtomKind.Integer && item.kind != AtomKind.Float) || !(item.number >= 0 && item.number <= 1) {
            return fail "window.clear: expected four numbers in 0..1"
        }
        out.window.clear.push(item.number)
    }
    for target in &platforms() {
        renderer := manifest_renderer(*values, target)?
        out.renderers[target] = renderer.selector.clone()
        out.renderer_chains[target] = renderer.chain.clone()
        optimize := manifest_text(*values, "optimize.{target}")?
        if optimize != "size" && optimize != "speed" {
            return fail "optimize.{target}: expected speed or size"
        }
        out.optimize[target] = optimize
    }
    out.assets = manifest_strings(*values, "assets.include")?
    for pattern in &out.resources.late {
        if !safe_asset_pattern(pattern) {
            return fail "assets.late: safe relative paths required"
        }
    }
    for pattern in &out.assets {
        p := strings.replace(pattern, "\\", "/")
        if p == "" || strings.starts(&p, "/") || (p.len > 1 && p[1] == ':') {
            return fail "assets.include: expected relative paths"
        }
        for c in &p {
            if c < 32 {
                return fail "assets.include: control character"
            }
        }
        for part in &strings.split(&p, "/") {
            if part == ".." {
                return fail "assets.include: parent traversal"
            }
        }
    }
    return ok out
}

fun manifest_load(path: &string) -> Manifest or string {
    text := read_config(path)?
    switch result_value in manifest_parse(&text) {
    case fail:
        e := result_value

        return fail "{path}: {e}"

    case ok:
        data := result_value

        return ok data
    }
}

fun manifest_source(data: *Manifest) -> string = manifest_code(*data, game_entry != "")

fun manifest_code(data: *Manifest, game: bool) -> string {
    title := strings.replace(strings.replace(json.encode(data.title), "{{", "{{{{"), "}}", "}}}}")
    colors: list[string]
    for c in &data.window.clear {
        s := "{c}"
        if !strings.contains(&s, ".") && !strings.contains(&s, "e") {
            s.push(".0")
        }
        colors.push(s)
    }
    scripts: list[string]
    for name in &data.scripts {
        scripts.push("{name}()")
    }
    script_source := "    return ok {{{strings.join(&scripts, ", ")}}}\n"
    if data.scripts_auto {
        script_source = "    return ok system.scripts()\n"
        if data.script_order.len > 0 {
            names: list[string]
            for name in &data.script_order {
                names.push(json.encode(name))
            }
            script_source = "    return system.order_scripts(system.scripts(), {{{strings.join(&names, ", ")}}})\n"
        }
    }
    imports: string = "import \"engine:backends/stream\"\n"
    startup: string = "    return ok none\n"
    if data.effects.include.len > 0 {
        imports.push("import \"engine:effects\"\nimport \"engine:internal/render\"\n")
        kinds: list[string]
        for name in &data.effects.include {
            kinds.push("render.EffectKind.{effect_kind(name)}")
        }
        startup = "    provider := effects.configure({{{strings.join(&kinds, ", ")}}}, {data.effects.max_batches})?\n    return ok provider\n"
    }
    w := &data.window
    helper := !game ? "" : "\nfun run_game() -> void or string {{\n    fx := game_effects()?\n    return system.run(game_window(), game_scripts()?, stream.driver(effects: fx, passes: game_passes()))\n}}\n"
    provider := !game ? "config" : "game_window"
    source := !game ? "project.manifest. Edit the manifest." : "main.k. Edit the game configuration."
    package_line := !game ? "package kontur\n\n" : ""
    return "// Generated by Kontur build from {source}\n{package_line}import \"engine:system\"\n{imports}\npub fun {provider}() -> system.Config {{\n    return system.Config{{title: {title}, window_w: {w.width}, window_h: {w.height},\n        screen_w: {w.screen_width}, screen_h: {w.screen_height}, clear: {{{strings.join(&colors, ", ")}}},\n        event_driven: {w.event_driven}, round_scale: {w.round_scale},\n        fps_counter: {w.fps_counter}, profiler: {w.profiler},\n        max_fps: {w.max_fps}, fixed_dt: {w.fixed_dt}, ui_zoom: {w.ui_zoom},\n        native_ui: {w.native_ui}, gamepads: {w.gamepads},\n        resource_upload_bytes: {data.resources.upload_bytes}, resource_uploads: {data.resources.uploads},\n        resource_upload_ms: {data.resources.upload_ms},\n        performance: {{texture_budget_mib: {data.performance.texture_budget_mib}, min_render_scale: {data.performance.min_render_scale},\n            thermal_fps: {data.performance.thermal_fps}, prewarm_shaders: {data.performance.prewarm_shaders}}}}}\n}}\n\nfun game_scripts() -> list[system.Script] or string {{\n{script_source}}}\n\nfun game_effects() -> stream.Effects? or string {{\n{startup}}}\n\nfun game_passes() -> u32 = {data.effects.passes}\n{helper}"
}

fun manifest_generate(data: *Manifest, path: &string, check: bool = false) -> void or string {
    text := manifest_source(*data)
    actual: string
    if kind(path) == 1 {
        actual = read(path) or ""
    }
    if actual == text {
        return ok
    }
    if check {
        return fail "{path}: stale; run build manifest"
    }
    return atomic_write(path, &text)
}

fun safe_asset_pattern(pattern: &string) -> bool {
    if pattern == "" || strings.starts(pattern, "/") || strings.contains(pattern, "\\") || strings.contains(pattern, ":") {
        return false
    }
    for byte in &pattern {
        if byte < 32 {
            return false
        }
    }
    for part in &strings.split(pattern, "/") {
        if part == ".." || part == "." || part == "" {
            return false
        }
    }
    return true
}
