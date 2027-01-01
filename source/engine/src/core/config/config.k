// Static game settings. The compiler reads the literal in main.k without
// running the application. Omitted fields get defaults from the game builder.
package config

pub struct Game {
    pub title, version: string
    pub version_code: int
    pub window: Window
    pub assets: Assets
    pub renderers: Renderers
    pub optimize: Targets
    pub android: Android
    pub apple: Apple
    pub web: Web
    pub network: Network
    pub audio: Audio
    pub effects: Effects
    pub resources: Resources
    pub performance: Performance
    pub stores: Stores
    pub project: Project
    pub defines, scripts, script_order: list[string]
}

pub struct Window {
    pub width, height, screen_width, screen_height: int
    pub clear: f64[4]
    pub event_driven, round_scale, fps_counter, profiler, native_ui, gamepads: bool
    pub max_fps: int
    pub fixed_dt, ui_zoom: f64
}

pub struct Assets {
    pub include, late: list[string]
    pub atlas: Atlas
}

pub struct Atlas {
    pub enabled: bool
    pub source, output: string
    pub max_size, padding, colors: int
}

pub struct Renderers {
    pub linux, windows, macos, web, android, ios: list[string]
}

pub struct Targets {
    pub linux, windows, macos, web, android, ios: string
}

pub struct Android {
    pub application_id, icon, orientation, signing_certificate_sha256, manifest_overlay, theme: string
    pub keystore, key_alias: string
    pub min_sdk, target_sdk: int
    pub opens, libs, extra_permissions, native_files, manifest_body, manifest_overlay_xml: list[string]
    pub default_permissions, back_navigation, store_main_library, show_system_bars, full_lto, pack_runtime: bool
}

pub struct Apple {
    pub bundle_id: string
}

pub struct Network {
    pub tls: string
    pub server, client: string
}

pub struct Audio {
    pub web: string
}

pub struct Effects {
    pub include: list[string]
    pub max_batches, passes: int
}

pub struct Resources {
    pub upload_bytes, uploads: int
    pub upload_ms: f64
}

// Optional at startup. Keep UI at native resolution and upload limits
// independent of the resident texture budget.
pub struct Performance {
    pub min_render_scale: f64
    pub texture_budget_mib, thermal_fps: int
    pub prewarm_shaders: bool
}

pub struct Stores {
    pub android, web, google_version, lock_file: string
}

pub struct Web {
    pub short_name, description, display, orientation, theme_color, background_color, icon: string
}

pub struct Project {
    pub target, recipe, source, arch, output_name: string
    pub engine: bool
    pub custom_targets: list[string]
}
