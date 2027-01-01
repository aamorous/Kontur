package builder

import "std:os"
import "std:fmt"
import "std:strings"
import "std:crypto"

project_engine: string
project_language: string
prepared: string
project_mode: bool

fun engine_dir() -> string = (project_engine == "" ? root : project_engine).clone()

fun engine_source_exists(folder: &string) -> bool {
    return kind("{folder}/src") == 2 || kind("{folder}/.internal/kengine") == 2
}

fun language_at_engine(folder: &string) -> string {
    if kind("{folder}/../kontur.c.in") == 1 && kind("{folder}/../../kontur.c") == 1 {
        return real("{folder}/../..")
    }
    if kind("{folder}/src") == 2 && kind("{folder}/../kontur.c") == 1 {
        return real("{folder}/..")
    }
    if kind("{folder}/src") == 2 && kind("{folder}/../lang/kontur.c") == 1 {
        return real("{folder}/../lang")
    }
    if kind("{folder}/lang/kontur.c") == 1 {
        return "{folder}/lang"
    }
    if kind("{folder}/../lang/lang/kontur.c") == 1 {
        return real("{folder}/../lang/lang")
    }
    return "{folder}/lang"
}

fun language_dir() -> string = project_language == "" ? language_at_engine(root) : project_language.clone()

struct Engine_Source_Path {
    current, legacy: string
}

fun engine_file(relative: &string) -> string {
    folder := engine_dir()
    // Flat engine sources still occur in previously exported SDKs.
    if kind("{folder}/{relative}") != 0 {
        return "{folder}/{relative}"
    }
    if strings.starts(relative, "vendor/") || strings.starts(relative, "tools/") || strings.starts(relative, "dev/") {
        base := distribution_dir()
        if strings.starts(relative, "vendor/") && kind("{base}/{relative}") != 0 {
            return "{base}/{relative}"
        }
        for pinned in &list[string] {
            "shaders", "xz", "builder"
        } {
            if strings.starts(relative, "tools/{pinned}/prebuilt") {
                tool := "{base}/vendor/{relative[6..]}"
                if kind(&tool) != 0 {
                    return tool
                }
            }
        }
        if strings.starts(relative, "dev/") {
            return "{base}/dev/graphics/{relative[4..]}"
        }
        if strings.starts(relative, "tools/") && kind("{base}/dev/{relative}") != 0 {
            return "{base}/dev/{relative}"
        }
    }
    for path in &list[Engine_Source_Path] {
        {
            "src/ui/font/", "src/font/"
        }, {"src/network/tls", "src/tls"}, {"dev/tests", "tests"},
    } {
        if strings.starts(relative, path.current) {
            return engine_file("{path.legacy}{relative[path.current.len..relative.len]}")
        }
    }
    if kind("{folder}/src") != 2 {
        for path in &list[Engine_Source_Path] {
            {
                "src/", ".internal/kengine/"
            }, {"platform/", ".internal/platform/"},
            {
                "vendor/", ".internal/vendor/"
            }, {"tools/builder", ".internal/tools/builder"},
            {
                "tools/xz/", ".internal/tools/xz/"
            }, {"tools/shaders/prebuilt/", ".internal/kengine/tools/prebuilt/"},
            {
                "tools/shaders/", "kengine/tools/"
            }, {"tests", "kengine/tests"},
        } {
            if strings.starts(relative, path.current) {
                return "{folder}/{path.legacy}{relative[path.current.len..relative.len]}"
            }
        }
    }
    return "{folder}/{relative}"
}

fun build_dir() -> string = "{root}/.build"

fun default_compiler() -> string = (project_mode ? executable : "{language_dir()}/kontur{suffix()}").clone()

fun default_manifest() -> string {
    if game_entry != "" {
        return game_entry.clone()
    }
    current := "{root}/project.manifest"
    return (kind(&current) == 1 ? current : "{root}/game.manifest").clone()
}

fun source_path(relative: &string) -> string {
    if prepared != "" && kind("{prepared}/{relative}") != 0 {
        return "{prepared}/{relative}"
    }
    own := "{root}/{relative}"
    return (kind(&own) != 0 ? own : "{engine_dir()}/{relative}").clone()
}

fun project_path(current, legacy: &string) -> string {
    path := "{root}/{current}"
    if kind(&path) != 0 {
        return path
    }
    return "{root}/{legacy}"
}

fun prepare_project_config(data: *Manifest) -> void or string {
    if project_engine == "" {
        return manifest_generate(*data, "{game_directory()}/game_manifest.k")
    }
    text := manifest_source(*data)
    key := crypto.hex(crypto.sha256(&text))
    folder := "{build_dir()}/generated/{key}"
    mkdir(&folder)?
    path := "{folder}/game_manifest.k"
    if kind(&path) != 1 || (read(&path) or "") != text {
        atomic_write(&path, &text)?
    }
    set_env("KONTUR_GENERATED_FOR", real(game_directory()))?
    set_env("KONTUR_GAME_ROOT", root)?
    return set_env("KONTUR_GENERATED_SOURCE", &path)
}

fun build_workspace() -> void or string {
    folder := real(".")
    if kind("{folder}/projects") != 2 {
        return fail "run kontur build --all from the workspace root containing projects/"
    }
    names := list_dir("{folder}/projects")?
    compiler := project_executable()
    failed: list[string]
    count := 0
    for name in &names {
        project := "{folder}/projects/{name}"
        if kind("{project}/project.manifest") != 1 && kind("{project}/build.k") != 1 && (game_entry_at(&project)?) == "" {
            continue
        }
        count += 1
        command: list[string] = {compiler.clone(), "build", project.clone()}
        switch reason in run(*command) {
        case fail:
            if os.stopping() {
                return fail reason.clone()
            }
            warn("{name}: {reason}")
            failed.push(name.clone())
        case ok:
        }
    }
    if count == 0 {
        return fail "no projects with main.k, project.manifest or build.k found"
    }
    if failed.len > 0 {
        return fail "failed projects: {strings.join(&failed, ", ")}"
    }
    return ok
}

fun find_project_engine() -> void or string {
    project_engine = env("KONTUR_ENGINE")
    if project_engine != "" {
        project_engine = absolute(project_engine)
    } else if kind("{root}/.internal/kengine") == 2 {
        project_engine = root.clone()
    } else {
        folder := root.clone()
        for {
            if engine_source_exists("{folder}/lang/engine") {
                project_engine = "{folder}/lang/engine"
                break
            }
            if engine_source_exists("{folder}/engine") {
                project_engine = "{folder}/engine"
                break
            }
            parent := os.path_dir(&folder).clone()
            if parent == folder || parent == "." {
                break
            }
            folder = parent.take()
        }
    }
    if project_engine == "" {
        project_engine = installed_engine()?
        if project_engine != "" {
            project_language = distribution_dir()
            return set_env("KONTUR_ENGINE", project_engine)
        }
    }
    if project_engine == "" || !engine_source_exists(project_engine) {
        return fail "cannot find the engine SDK for {root}; set KONTUR_ENGINE"
    }
    project_language = language_at_engine(project_engine)
    return set_env("KONTUR_ENGINE", project_engine)
}

// Only opt in at the beginning of the recipe. Ordinary language projects
// also have build.k hooks, including hooks that import engine packages.
fun engine_recipe(source: &string) -> bool {
    header := strings.trim_left(source)
    end := strings.index(header, "\n") or header.len
    return strings.trim(header[0..end]) == "// kontur:engine"
}

fun engine_project(settings: *map[string, Value]) -> bool or string {
    if settings.has("project.engine") {
        return manifest_bool(*settings, "project.engine")
    }
    for key, _ in &settings {
        if strings.starts(key, "game.") || strings.starts(key, "window.") || strings.starts(key, "renderers.") {
            return ok true
        }
    }
    return ok false
}

fun android_sdk_root() -> string {
    sdk := env("ANDROID_HOME", env("ANDROID_SDK_ROOT"))
    if sdk != "" {
        return sdk
    }
    home := env("HOME")
    if host_os() == "windows" {
        home = env("LOCALAPPDATA")
    }
    if home == "" {
        return ""
    }
    if host_os() == "macos" {
        return "{home}/Library/Android/sdk"
    }
    return "{home}/Android/Sdk"
}

fun android_ndk_root(sdk: &string) -> string {
    explicit := env("ANDROID_NDK_HOME", env("ANDROID_NDK_ROOT", env("ANDROID_NDK")))
    if explicit != "" || sdk == "" {
        return explicit
    }
    names := list_dir("{sdk}/ndk") or return ""
    found: string
    for name in &names {
        candidate := "{sdk}/ndk/{name}"
        if kind("{candidate}/toolchains/llvm/prebuilt") == 2 {
            found = candidate
        }
    }
    return found
}

fun android_manager(sdk: &string) -> string or string {
    name := host_os() == "windows" ? "sdkmanager.bat" : "sdkmanager"
    existing := latest("{sdk}/cmdline-tools", "bin/{name}") or which(name)
    if existing != "" {
        return ok existing
    }
    if host_os() != "linux" {
        return fail "Install Android SDK Command-line Tools in {sdk}/cmdline-tools/latest"
    }
    parent := "{sdk}/cmdline-tools"
    mkdir(&parent)?
    lease := cache_lock("{parent}/setup.lock")?
    target := "{parent}/latest"
    manager := "{target}/bin/sdkmanager"
    if kind(&manager) == 1 {
        return ok manager
    }
    if kind(&target) != 0 {
        return fail "Incomplete SDK Command-line Tools in {target}"
    }
    archive := "{parent}/commandlinetools-linux-11076708.zip"
    verified_download(&archive, "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip",
        "2d2d50857e4eb553af5a6dc3ad507a17adf43d115264b1afc116f95c92e5e258")?
    staging := "{parent}/install-{pid()}"
    mkdir(&staging)?
    defer {
        _ = remove_tree(&staging)
    }
    unpack: list[string] = {"unzip", "-q", archive.clone(), "-d", staging.clone()}
    run(*unpack)?
    rename("{staging}/cmdline-tools", &target)?
    _ = remove(&archive)
    return ok manager
}

fun android_debug_key() -> string or string {
    home := env("HOME", env("USERPROFILE"))
    if home == "" {
        return fail "Set HOME or USERPROFILE for the Android development key"
    }
    return ok "{home}/.android/kontur-debug.keystore"
}

fun android_tools_ready(tools: &string) -> bool {
    return kind("{tools}/aapt2{suffix()}") == 1 && kind("{tools}/zipalign{suffix()}") == 1 && kind("{tools}/lib/apksigner.jar") == 1
}

fun setup_android() -> void or string {
    sdk := android_sdk_root()
    if sdk == "" || which("java") == "" {
        return fail "Android requires JDK 17+ in PATH and ANDROID_HOME or a home directory"
    }
    tools := "{sdk}/build-tools/35.0.0"
    packages: list[string]
    if kind("{sdk}/platforms/android-35/android.jar") != 1 {
        packages.push("platforms;android-35")
    }
    if !android_tools_ready(&tools) {
        packages.push("build-tools;35.0.0")
    }
    if android_ndk_root(&sdk) == "" {
        packages.push("ndk;27.2.12479018")
    }
    if packages.len > 0 {
        manager := android_manager(&sdk)?
        command: list[string] = {manager, "--sdk_root={sdk}"}
        append_more(*command, &packages)
        run(*command)?
    }
    ndk := android_ndk_root(&sdk)
    if ndk == "" || kind("{sdk}/platforms/android-35/android.jar") != 1 || !android_tools_ready(&tools) {
        return fail "Incomplete Android SDK in {sdk}. Review sdkmanager licenses and retry"
    }
    clang := latest("{ndk}/toolchains/llvm/prebuilt", "bin/clang{suffix()}")?
    _ = latest("{ndk}/toolchains/llvm/prebuilt", "bin/llvm-strip{suffix()}")?
    check: list[string] = {clang, "--version"}
    run(*check)?
    key := android_debug_key()?
    if kind(&key) == 0 {
        mkdir(os.path_dir(&key))?
        generate := android_keytool_command()?
        append_more(*generate, {"-genkeypair", "-keystore", key.clone(), "-storepass", "android", "-keypass", "android", "-alias", "konturdebug", "-keyalg", "RSA", "-validity", "10000", "-dname", "CN=Kontur Debug"})
        run(*generate, echo: false)?
    }
    fmt.println("Android SDK: {sdk}\nNDK: {ndk}\nkontur build release android")
    return ok
}

fun project_command(args: *list[string]) -> void or string {
    if args.len >= 2 && args[1] == "setup" {
        if args.len >= 3 && args[2] == "shaders" {
            return shader_setup(args)
        }
        if args.len != 3 || args[2] != "android" {
            return fail "kontur setup android | kontur setup shaders [--check|--remove]"
        }
        return setup_android()
    }
    if args.len >= 2 && args[1] == "init" {
        return init_command(args)
    }
    if args.len >= 2 && (args[1] == "pack" || args[1] == "unpack") {
        return archive_command(args)
    }
    if args.len >= 3 && args[1] == "self" && args[2] == "engine" {
        if args.len == 3 || (args.len == 4 && args[3] == "--path") {
            fmt.println(installed_engine()?)
            return ok
        }
        if args.len != 4 || args[3] == "" || strings.starts(args[3], "-") {
            return fail "kontur self engine [--path|NEW_DIRECTORY]"
        }
        return unpack_engine(engine_archive(), args[3])
    }
    if args.len == 3 && args[1] == "self" && args[2] == "install" {
        return install_cli()
    }
    if args.len > 2 && args[1] == "build" && args[2] == "--all" {
        if args.len != 3 {
            return fail "kontur build --all uses each project's default target and output"
        }
        return build_workspace()
    }
    root = real(".")
    i := 2
    if i < args.len && !strings.starts(args[i], "-") {
        if args[1] == "project-tool" && args[i] == "engine" && kind(args[i]) == 0 {
            // Keep the SDK tools callable from an ordinary directory with no project.
            sdk := env("KONTUR_ENGINE")
            root = sdk == "" ? installed_engine()? : real(&sdk)
        } else {
            root = real(args[i])
        }
        i += 1
    }
    game_entry = ""
    if kind(root) == 1 && os.path_base(root) == "main.k" {
        game_entry = root.clone()
    } else if root != "" && kind(root) == 2 {
        game_entry = game_entry_at(root)?
    } else {
        return fail "expected a project directory or main.k"
    }
    if game_entry != "" {
        root = game_root(game_entry)
    }
    project_dir := root.clone()
    entry_manifest := game_entry == "" ? "{root}/project.manifest" : game_entry.clone()
    settings: map[string, Value]
    if kind(&entry_manifest) == 1 {
        settings = project_values(&entry_manifest)?
    }
    manifest := entry_manifest.clone()
    profile_target: string
    if settings.has("profile.manifest") || settings.has("profile.target") {
        if settings.len != 2 {
            return fail "a build profile takes profile.manifest and profile.target"
        }
        source := manifest_text(*settings, "profile.manifest")?
        manifest = real(os.path_join(&project_dir, &source))
        if kind(&manifest) != 1 || manifest == entry_manifest {
            return fail "invalid profile.manifest: {source}"
        }
        profile_target = manifest_text(*settings, "profile.target")?
        if profile_target == "" {
            return fail "missing profile.target"
        }
        root = os.path_dir(&manifest).clone()
        if os.path_base(&manifest) == "main.k" {
            game_entry = manifest.clone()
            root = game_root(&manifest)
        }
    }
    project_mode = true
    process_directory = root.clone()
    executable = project_executable()
    if i < args.len && args[i] == "--rebuild" {
        i += 1
    }
    words: list[string] = {executable.clone()}
    for idx in i..args.len {
        if args[idx] == "--" {
            break
        }
        if args[idx] == "--manifest" {
            if idx + 1 == args.len {
                return fail "missing file after --manifest"
            }
            manifest = absolute(args[idx + 1])
        }
    }
    if manifest != entry_manifest {
        settings = project_values(&manifest)?
    }
    if settings.has("profile.manifest") {
        return fail "a build profile must select a project manifest"
    }
    output_name := project_output_name(*settings)?
    custom := settings.has("project.recipe")
    if custom && (manifest_text(*settings, "project.recipe")?) != "custom" {
        return fail "unknown project.recipe"
    }
    target := host_os()
    if settings.has("project.target") {
        target = manifest_text(*settings, "project.target")?
    }
    if profile_target != "" {
        target = profile_target.clone()
    }
    tool := args[1] == "project-tool"
    if tool && i < args.len && !strings.starts(args[i], "-") {
        target = args[i].clone()
        i += 1
    }
    words.push(target.clone())
    run_args: list[string]
    for i < args.len {
        arg := args[i].clone()
        i += 1
        if arg == "--" {
            for i < args.len {
                run_args.push(args[i].clone())
                i += 1
            }
            break
        }
        if arg == "--os" {
            if i == args.len {
                return fail "missing target after --os"
            }
            words[1] = args[i].clone()
            i += 1
        } else {
            words.push(arg)
        }
    }
    if profile_target != "" && !(tool && target == "config") && !contains_arg(*words, "--manifest") {
        words.push("--manifest")
        words.push(manifest.clone())
    }
    target = words[1].clone()
    if settings.has("project.arch") && !tool && !contains_arg(*words, "--arch") && !contains_arg(*words, "--android-arch") {
        arch := project_arch(manifest_text(*settings, "project.arch")?)
        if arch != "x64" && arch != "arm64" && arch != "wasm32" {
            return fail "project.arch: expected x64, arm64 or wasm32"
        }
        words.push("--arch")
        words.push(arch)
    }
    if settings.has("project.custom_targets") {
        targets := manifest_strings(*settings, "project.custom_targets")?
        supported := contains_arg(*targets, &target)
        // Without an exclusive recipe, custom_targets overrides selected
        // platforms and leaves the remaining platforms to the game builder.
        if !supported && (args[1] == "build" || args[1] == "run") {
            if target == "aab" && contains_arg(*targets, "android") {
                return fail "this custom Android recipe produces APK only"
            }
            if custom {
                return fail "unsupported target {target} for this recipe"
            }
        }
        custom = custom || supported
    }
    launching := args[1] == "run"
    if launching && target != host_os() {
        return fail "kontur run requires host OS {host_os()}"
    }
    typed := manifest == entry_manifest && kind(&entry_manifest) != 1 && kind("{root}/build.k") == 1 && engine_recipe(read("{root}/build.k")?)
    uses_engine := typed || (engine_project(*settings)?)
    if uses_engine || tool {
        find_project_engine()?
    }
    if args[1] == "check" || args[1] == "ir" || args[1] == "c" || args[1] == "test" || args[1] == "analyze" || args[1] == "profile" {
        // An external platform launcher has a Kontur build recipe, while
        // the platform sources themselves are outside the language frontend.
        if custom && !uses_engine && game_entry != "" {
            recipe := "{root}/build.k"
            if kind(&recipe) != 1 {
                return fail "missing custom recipe build.k"
            }
            if args[1] == "check" {
                command: list[string] = {executable.clone(), "check", recipe}
                for flag in &words[2..words.len] {
                    command.push(flag.clone())
                }
                return run(*command, false)
            }
            return fail "inspect the build.k recipe or a Kontur source file directly"
        }
        return game_inspect(args[1], *words, *run_args)
    }
    if tool && target == "config" {
        if words.len != 2 || run_args.len > 0 {
            return fail "kontur project-tool PROJECT config"
        }
        text := read_config(&manifest)?
        if uses_engine && !custom {
            _ = manifest_load(&manifest)?
        }
        fmt.print(text)
        return ok
    }
    if args[1] == "build" && run_args.len != 0 {
        return fail "arguments after -- require kontur run"
    }
    if !uses_engine && !custom && !tool {
        return build_language_project(*words, *run_args, launching, &project_dir, &manifest)
    }
    if (target == "android" || target == "aab") && !contains_arg(*words, "--android-arch") {
        for idx in 2..words.len {
            if words[idx] == "--arch" && idx + 1 < words.len {
                words.push("--android-arch")
                words.push(words[idx + 1].clone())
                break
            }
        }
    }
    if contains_arg(*words, "--help") || contains_arg(*words, "-h") || contains_arg(*words, "--version") {
        return parse_options(*words)
    }
    available := platforms()
    if !contains_arg(*available, &target) && target != "aab" {
        if !tool {
            return fail "unknown target {target}"
        }
        if typed && !contains_arg(*words, "--manifest") && (target == "manifest" || target == "android-manifest" || target == "check-scripts") {
            output := "{build_dir()}/tools/{target}"
            lock := cache_lock("{output}.lock")?
            prepare_recipe(target == "android-manifest" ? "android" : host_os(), host_arch(), &output, &manifest)?
            words.push("--manifest")
            words.push("{prepared}/project.manifest")
            return dispatch_args(*words)
        }
        return dispatch_args(*words)
    }
    if !contains_arg(*words, "--out") {
        words.push("--out")
        words.push("{project_dir}/.build/{target}")
    }
    if !contains_arg(*words, "--manifest") {
        words.push("--manifest")
        words.push(manifest.clone())
    }
    parse_options(*words)?
    if launching && options.arch != "" && options.arch != host_arch() {
        return fail "kontur run requires host architecture {host_arch()}"
    }
    if custom && settings.has("project.target") && target != (manifest_text(*settings, "project.target")?) {
        return fail "unsupported target {target} for this recipe"
    }
    options.dev = launching && !custom && !options.debug && !options.asan && !options.watch
    if launching && options.watch {
        append_flags(*options.arguments, *run_args)
    }
    build_project(custom)?
    if !launching || options.watch {
        return ok
    }
    stem := artifact_stem(&output_name)
    path := host_os() == "macos" ? "{options.out}/{artifact_bundle(&output_name)}/Contents/MacOS/{stem}" : "{options.out}/{stem}{suffix()}"
    if custom {
        relative := strings.trim(read("{prepared}/executable.txt")?).clone()
        if !safe_asset_pattern(&relative) {
            return fail "invalid executable path in recipe output"
        }
        path = "{options.out}/{relative}"
    }
    command: list[string] = {path.clone()}
    append_more(*command, &run_args)
    process_directory = os.path_dir(path).clone()
    return run(*command)
}

fun build_project(custom: bool) -> void or string {
    out := options.out.clone()
    if custom && kind("{root}/build.k") != 1 {
        return fail "missing custom recipe build.k"
    }
    mkdir(&out)?
    output_bounds := "{real(&out)}/"
    for source in &list[string] {
        root.clone(), engine_dir(), language_dir(), "{root}/assets", "{root}/scripts"
    } {
        if strings.starts("{absolute(source)}/", &output_bounds) {
            return fail "output overlaps project sources: {out}"
        }
    }
    if strings.starts(&output_bounds, "{root}/assets/") || strings.starts(&output_bounds, "{root}/scripts/") || (engine_dir() != root && strings.starts(&output_bounds, "{engine_dir()}/")) || strings.starts(&output_bounds, "{language_dir()}/") {
        return fail "output overlaps project sources: {out}"
    }
    lock := cache_lock("{out}/.project.lock")?
    if project_engine != "" {
        setup_archive_tools()?
    }
    if kind("{root}/build.k") == 1 {
        if custom && (options.check || options.watch || options.android_bundle || options.package_only || options.debug || options.asan || options.defines.len != 0 || options.native_options.len != 0 || options.size) {
            return fail "these options are unsupported by the custom package recipe"
        }
        if custom {
            if project_engine != "" {
                setup_shaders()?
            }
            set_env("KONTUR_PROJECT_CC", options.cc)?
            set_env("KONTUR_PROJECT_RENDERER", options.renderer)?
        }
        if options.android_sdk != "" {
            set_env("ANDROID_HOME", options.android_sdk)?
        }
        if options.build_tools != "" {
            set_env("ANDROID_BUILD_TOOLS", options.build_tools)?
        }
        if options.android_jar != "" {
            set_env("ANDROID_JAR", options.android_jar)?
        }
        prepare_recipe(options.target, hook_arch(), &out, options.manifest)?
        if kind("{prepared}/project.manifest") == 1 {
            options.manifest = "{prepared}/project.manifest"
        }
        if options.target == "android" && kind("{prepared}/best-compression") == 1 {
            set_env("KONTUR_ANDROID_BEST_COMPRESSION", "1")?
        }
    }
    if custom {
        return ok
    }
    return build_application()
}

fun prepare_recipe(target, arch, out, manifest: &string) -> void or string {
    key := crypto.hex(crypto.sha256("{out}|{target}|{arch}|{manifest}"))
    prepared = "{build_dir()}/prepare/{key}"
    mkdir(prepared)?
    for name in &list[string] {
        "overlays.txt", "project.manifest", "executable.txt", "best-compression"
    } {
        path := "{prepared}/{name}"
        if kind(&path) == 1 {
            remove(&path)?
        }
    }
    set_env("KONTUR_PROJECT_ROOT", root)?
    set_env("KONTUR_ENGINE_ROOT", project_engine)?
    set_env("KONTUR_PROJECT_PREPARE", prepared)?
    input := manifest.clone()
    if os.path_base(manifest) == "main.k" {
        input = "{prepared}/settings.toml"
        atomic_write(&input, read_config(manifest)?)?
    }
    set_env("KONTUR_PROJECT_ANDROID_MANIFEST", "")?
    set_env("KONTUR_PROJECT_OUTPUT_NAME", "")?
    set_env("KONTUR_PROJECT_RENDERER_CHAIN", "")?
    set_env("KONTUR_PROJECT_ANDROID_KEY_ALIAS", "")?
    set_env("KONTUR_PROJECT_VERSION", "")?
    if kind(&input) == 1 {
        settings := project_values(&input)?
        set_env("KONTUR_PROJECT_OUTPUT_NAME", project_output_name(*settings)?)?
        if settings.has("game.version") {
            set_env("KONTUR_PROJECT_VERSION", manifest_text(*settings, "game.version")?)?
        }
        if target == "android" && settings.has("android.manifest_body") {
            data := manifest_load(&input)?
            renderer := selected_renderer(*data, "android", options.renderer)?
            set_env("KONTUR_PROJECT_RENDERER", renderer.selector)?
            set_env("KONTUR_PROJECT_RENDERER_CHAIN", renderer.chain)?
            path := "{prepared}/AndroidManifest.xml"
            android_write_manifest(*data, &path)?
            set_env("KONTUR_PROJECT_ANDROID_MANIFEST", &path)?
            if data.android.keystore != "" && env("KONTUR_ANDROID_KEYSTORE") == "" {
                key := data.android.keystore == "@debug" ? android_debug_key()? : os.path_join(root, data.android.keystore).clone()
                set_env("KONTUR_ANDROID_KEYSTORE", &key)?
            }
            set_env("KONTUR_PROJECT_ANDROID_KEY_ALIAS", data.android.key_alias)?
        }
    }
    hook: list[string] = {executable.clone(), "run", "{root}/build.k", "--", target.clone(), arch.clone(), out.clone(), input, executable.clone()}
    return run(*hook)
}

fun build_language_project(words, arguments: *list[string], launching: bool, project_dir, manifest: &string) -> void or string {
    target := words[1].clone()
    available := platforms()
    if !contains_arg(*available, &target) {
        return fail "unknown target {target}"
    }
    source := kind("{root}/main.k") != 1 && kind("{root}/scripts") == 2 ? "{root}/scripts" : root.clone()
    command: list[string] = {executable.clone(), "build-source", source, "--os", target.clone()}
    out := "{project_dir}/.build/{target}"
    binary: string
    arch := host_arch()
    if target == "web" {
        arch = "wasm32"
    } else if target == "android" || target == "ios" {
        arch = "arm64"
    }
    shared := false
    i := 2
    for i < words.len {
        flag := words[i].clone()
        i += 1
        switch flag {
        case "--out", "-o", "--arch", "--manifest", "--cc", "--backend", "--jobs", "-j", "--cpu", "-D", "--c-flag", "--c-include", "--c-libdir", "--c-lib", "--asset", "--asset-mode":
            if i == words.len {
                return fail "missing value after {flag}"
            }
            value := words[i].clone()
            i += 1
            switch flag {
            case "--out":
                out = absolute(&value)
            case "-o":
                binary = absolute(&value)
            case "--manifest":
            case "-D":
                command.push("-D{value}")
            case:
                if flag == "--arch" {
                    switch value {
                    case "amd64", "x86_64", "x86-64":
                        arch = "x64"
                    case "aarch64":
                        arch = "arm64"
                    case "wasm":
                        arch = "wasm32"
                    case "x64", "arm64", "wasm32":
                        arch = value.clone()
                    case:
                        return fail "unknown architecture {value}"
                    }
                }
                command.push(flag)
                command.push(value)
            }
        case "--help", "-h":
            help: list[string] = {executable.clone(), "--help"}
            return run(*help, false)
        case:
            shared = shared || flag == "--shared" || flag == "--hot-module"
            command.push(flag)
        }
    }
    if launching && (shared || arch != host_arch()) {
        return fail "kontur run requires an executable for {host_os()}/{host_arch()}"
    }
    if binary == "" {
        name := os.path_base(root)
        if shared && (target == "macos" || target == "ios") {
            name = "lib{name}.dylib"
        } else {
            ext := target == "windows" ? (shared ? ".dll" : ".exe") : target == "web" ? ".js" : shared ? ".so" : ""
            name = "{name}{ext}"
        }
        binary = "{out}/{name}"
    } else {
        out = os.path_dir(&binary).clone()
    }
    mkdir(&out)?
    {
        key := crypto.hex(crypto.sha256(real(&out)))
        lock := cache_lock("{build_dir()}/output-{key}.lock")?
        if kind("{root}/build.k") == 1 {
            prepare_recipe(&target, &arch, &out, manifest)?
        }
        command.push("-o")
        command.push(binary.clone())
        run(*command, false)?
    }
    if !launching {
        return ok
    }
    program: list[string] = {binary.take()}
    append_more(*program, arguments)
    return run(*program, false)
}

fun hook_arch() -> string {
    if options.target == "android" {
        return options.android_arch.clone()
    }
    return (options.arch == "" ? host_arch() : options.arch).clone()
}
