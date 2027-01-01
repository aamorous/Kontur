import "engine:config"
import "engine:system"
import "engine:model"

config.game({
    title: "My game",
    version: "1.0.0",
    version_code: 1,

    // Window and frame rate
    window: {
        width: 960, height: 540,
        clear: {0.035, 0.045, 0.06, 1},
        max_fps: 60,          // 0 removes the engine frame cap
        event_driven: false,  // set to true for a static interface
        fps_counter: false,
        profiler: false,
        fixed_dt: 0,          // simulation step in seconds, 0 for a variable step
        ui_zoom: 1,
        round_scale: false,
        native_ui: false,
        gamepads: false,
        // screen_width: 960, screen_height: 540
    },
    performance: {
        min_render_scale: 1,     // 0.5 to 1, use 0.75 for adaptive 3D resolution
        texture_budget_mib: 128, // per texture streaming service
        thermal_fps: 0,          // 30 caps FPS when the Android device gets hot
        prewarm_shaders: false   // prepare extra variants on startup
    },
    resources: {
        upload_bytes: 4194304, // 4 MiB per frame
        uploads: 1,            // operations per frame
        upload_ms: 2           // time budget for starting uploads, in ms
    },

    // Choose the renderer order and optimize for speed or size on each target.
    renderers: {
        linux: {"gl"}, windows: {"native"}, macos: {"metal"},
        android: {"native"}, ios: {"metal"}, web: {"webgl2"}
    },
    optimize: {
        linux: "speed", windows: "speed", macos: "speed",
        android: "speed", ios: "speed", web: "size"
    },
    project: {
        engine: true,
        output_name: "game",
        // target: "android", arch: "arm64"
    },

    // Paths are relative to assets. The first run needs no external files.
    assets: {
        include: {},
        late: {},
        atlas: {
            enabled: false, source: "images", output: "generated/atlas",
            max_size: 1024, padding: 2, colors: 0
        }
    },
    defines: {},

    // Set your own application IDs before publishing.
    android: {
        application_id: "org.example.game",
        min_sdk: 26, target_sdk: 35,
        orientation: "fullUser", icon: "",
        default_permissions: false, extra_permissions: {},
        back_navigation: false, show_system_bars: false,
        full_lto: false, pack_runtime: false, store_main_library: false,
        opens: {}, libs: {}, native_files: {},
        // theme: "@style/GameTheme", manifest_overlay: "android/overlay.xml",
        // manifest_body: {}, manifest_overlay_xml: {},
        keystore: "@debug", // Replace the debug key with your signing key for release.
        // keystore: "android/game.jks", key_alias: "game",
        // signing_certificate_sha256: "..."
    },
    apple: {bundle_id: "org.example.game"},
    web: {
        short_name: "Game", description: "",
        display: "standalone", orientation: "any",
        theme_color: "#09100f", background_color: "#09100f", icon: ""
    },
    audio: {web: "mixer"},
    network: {
        tls: "auto",
        // server: "https://example.org", client: "org.example.game"
    },
    stores: {
        android: "none", web: "none",
        google_version: "8.0.0", lock_file: "store-sdk.lock"
    },

    // With run_game() you can choose effects and script order.
    // effects: {include: {"blur"}, max_batches: 512, passes: 8},
    // script_order: {"input", "player"},
    // You can also name factories explicitly to control which scripts run.
    // scripts: {"input_script", "player_script"}
})

// For a custom build.k recipe, set recipe: "custom" and custom_targets: {"android"} in project.
// A separate build profile needs only project: {source: "../main.k", target: "android"}.

cube: model.Mesh
angle: f32

fun setup_scene() -> void or string {
    cube = model.cube()?
    model.look_at({2, 1.5, 3}, {})
    return ok
}

fun rotate_cube(dt: f32) {
    angle += 40 * dt
    if angle >= 360 {
        angle -= 360
    }
}

fun paint_scene() -> void or string {
    return model.draw(cube, rotation: vec3{0, angle, 0}, color: {0.12, 0.72, 0.62, 1})
}

fun main() -> void or string {
    return system.run(init: setup_scene, update: rotate_cube, draw: paint_scene, settings: game_window())
}
