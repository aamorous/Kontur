package builder

@c("flag", "-D_POSIX_C_SOURCE=200809L", "-D_GNU_SOURCE")

import "std:os"
import "std:strings"
import "std:zip"
import "std:fmt"

fun zip_add(files: *list[zip.File], source, name: &string) -> void or string {
    data := read(source)?
    // Replacing an existing entry must not leave duplicate names in an APK.
    for i in 0..files.len {
        if files[i].name == name {
            files[i].data = data
            return ok
        }
    }
    files.push({name: (name).clone(), data: data})
    return ok
}

// An extension can start with a digit (3mf, 3ds, 7z). Manifest keys
// and Java identifiers have a different grammar.
fun android_extension_valid(ext: &string) -> bool {
    if ext.len == 0 || ext.len > 16 {
        return false
    }
    for i in 0..ext.len {
        if !bare_key(ext[i]) || ext[i] == '-' {
            return false
        }
    }
    return true
}

fun android_open_extension(value: &string) -> string {
    ext := strings.to_lower(value)
    if ext.starts(".") {
        ext = ext[1..].clone()
    }
    if !android_extension_valid(&ext) {
        return ""
    }
    return ext
}

fun android_open_mimes(ext: &string) -> string {
    return ext == "shcm" ? "application/vnd.kontur.project" :
    ext == "qet" ? "application/x-qet-project application/xml text/xml" :
    ext == "fcstd" ? "application/x-freecad application/vnd.freecad application/x-extension-fcstd model/vnd.freecad" :
    ext == "glb" ? "model/gltf-binary" : ext == "gltf" ? "model/gltf+json" :
    ext == "3mf" ? "model/3mf application/vnd.ms-package.3dmanufacturing-3dmodel+xml" :
    ext == "ply" ? "model/ply application/ply application/x-ply" :
    ext == "stl" ? "model/stl model/x.stl-binary model/x.stl-ascii application/sla application/vnd.ms-pki.stl" :
    ext == "step" || ext == "stp" ? "model/step model/x.stp model/x.step application/step application/x-step application/stp application/x-stp" :
    ext == "pdf" ? "application/pdf" : ext == "svg" ? "image/svg+xml" :
    ext == "dxf" ? "image/vnd.dxf application/dxf image/x-dxf application/x-dxf" :
    ext == "obj" ? "model/obj text/x-wavefront-obj application/x-wavefront-obj" :
    ext == "dae" ? "model/vnd.collada+xml" :
    ext == "gbxml" ? "application/gbxml+xml" :
    ext == "gml" || ext == "citygml" ? "application/gml+xml application/citygml+xml" :
    ext == "cityjson" ? "application/city+json application/cityjson+json application/json" :
    ext == "ifcxml" ? "application/ifc+xml" :
    ext == "ifczip" ? "application/x-ifczip application/ifczip" :
    ext == "ifc" ? "application/x-ifc model/ifc model/vnd.ifc application/ifc" :
    ext == "zip" ? "application/zip application/x-zip application/x-zip-compressed multipart/x-zip" :
    ext == "xz" ? "application/x-xz application/xz" :
    ext == "tar" ? "application/x-tar application/x-gtar" :
    ext == "txz" ? "application/x-xz-compressed-tar application/x-txz" : "application/octet-stream"
}

fun android_opens(data: *Android) -> string {
    if data.opens.len == 0 {
        return ""
    }
    mimes: list[string]
    seen: map[string, bool]
    extensions: map[string, bool]
    paths: string = ""
    for value in &data.opens {
        ext := android_open_extension(value)
        if ext == "" || extensions.has(ext) {
            continue
        }
        extensions[ext.clone()] = true
        for mime in &strings.fields(android_open_mimes(&ext)) {
            if !seen.has(mime) {
                seen[mime] = true
                mimes.push("<data android:mimeType=\"{mime}\"/>")
            }
        }
        variants: list[string] = {ext.clone(), strings.to_upper(&ext)}
        if ext == "fcstd" {
            variants.push("FCStd")
        }
        for ending in &variants {
            // Android29/30 simple-glob patterns do not backtrack. Cover
            // several preceding dots, including dotted folders/file versions.
            prefix: string = ".*"
            for depth in 0..8 {
                suffix := depth == 0 ? " android:pathSuffix=\".{ending}\"".clone() : ""
                paths.push("<data android:pathPattern=\"{prefix}\\\\.{ending}\"{suffix}/>")
                prefix.push("\\\\..*")
            }
        }
    }
    if extensions.len == 0 {
        return ""
    }
    // Many document providers use these generic types even for a file whose
    // display name has the correct suffix. Opaque content URIs cannot be
    // filtered by that separate display name; validate content after opening.
    for mime in &strings.fields("application/octet-stream application/binary application/x-unknown text/plain") {
        if !seen.has(mime) {
            seen[mime] = true
            mimes.push("<data android:mimeType=\"{mime}\"/>")
        }
    }
    types := strings.join(&mimes, "")
    out := "<intent-filter><action android:name=\"android.intent.action.VIEW\"/><category android:name=\"android.intent.category.DEFAULT\"/><category android:name=\"android.intent.category.BROWSABLE\"/><data android:scheme=\"content\"/><data android:scheme=\"file\"/>{types}</intent-filter>".clone()
    out.push("<intent-filter><action android:name=\"android.intent.action.VIEW\"/><category android:name=\"android.intent.category.DEFAULT\"/><category android:name=\"android.intent.category.BROWSABLE\"/><data android:scheme=\"content\"/><data android:scheme=\"file\"/><data android:host=\"*\"/>{paths}</intent-filter>")
    out.push("<intent-filter><action android:name=\"android.intent.action.SEND\"/><category android:name=\"android.intent.category.DEFAULT\"/>{types}</intent-filter>")
    return out
}

fun android_permissions(data: *Android) -> string {
    names: list[string]
    if !data.omit_default_permissions {
        names = {"android.permission.INTERNET", "android.permission.VIBRATE", "android.permission.ACCESS_NETWORK_STATE", "android.permission.POST_NOTIFICATIONS"}
    }
    for permission in &data.extra_permissions {
        names.push(permission.clone())
    }
    seen: map[string, bool]
    out: string
    for permission in &names {
        if !seen.has(permission) {
            seen[permission.clone()] = true
            out.push("<uses-permission android:name=\"{xml(permission)}\"/>")
        }
    }
    return out
}

fun android_prepare_icon(data: *Android, out: &string) -> void or string {
    target := "{out}/res/drawable-nodpi/icon.png"
    remove(&target)?
    mkdir("{out}/res")?
    if data.icon != "" {
        copy("{root}/assets/{data.icon}", &target)?
    }
    return ok
}

// Store builds wrap exactly the launcher selected by plain Android
// builds, including the shared launcher of a Kontur-only project.
fun android_launcher(folder: &string) -> string {
    local := "{folder}/Main.java"
    return kind(&local) == 1 ? local : engine_file("platform/android/Main.java")
}

fun android_project_sources(folder: &string, skip_main: bool = false) -> list[string] or string {
    if kind("{folder}/Main.java") != 1 {
        // Plain engine apps need no application-specific Java launcher.
        if skip_main {
            return ok {}
        }
        return ok {android_launcher(folder)}
    }
    sources: list[string]
    names := list_dir(folder)?
    for name in &names {
        if strings.ends(name, ".java") && !(skip_main && name == "Main.java") && kind("{folder}/{name}") == 1 {
            sources.push("{folder}/{name}")
        }
    }
    return ok sources
}

fun android_library_selected(data: *Android, name: &string) -> bool {
    for library in &data.libs {
        if library == name {
            return true
        }
    }
    return false
}

fun android_manifest(data: *Manifest) -> string {
    header := "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"{xml(data.android.application_id)}\" android:versionCode=\"{data.version_code}\" android:versionName=\"{xml(data.version)}\">\n<uses-sdk android:minSdkVersion=\"{data.android.min_sdk}\" android:targetSdkVersion=\"{data.android.target_sdk}\"/>\n"
    if data.android.manifest_body.len != 0 {
        body := strings.join(data.android.manifest_body, "\n")
        body = strings.replace(&body, "@KONTUR_TITLE@", xml(data.title))
        body = strings.replace(&body, "@KONTUR_APPLICATION_ID@", xml(data.android.application_id))
        return "{header}{body}\n</manifest>"
    }
    chain := options.target == "android" && options.renderer_chain != "" ? options.renderer_chain.clone() : data.renderer_chains["android"].clone()
    features: string = ""
    if renderer_has(&chain, "gles2") || renderer_has(&chain, "gles") {
        version := renderer_has(&chain, "gles2") ? "0x00020000" : "0x00030000"
        features.push("<uses-feature android:glEsVersion=\"{version}\" android:required=\"true\"/>\n")
    }
    if renderer_has(&chain, "vulkan") {
        features.push("<uses-feature android:name=\"android.hardware.vulkan.version\" android:version=\"4194304\" android:required=\"false\"/>\n")
    }
    icon := data.android.icon != "" ? " android:icon=\"@drawable/icon\"".clone() : ""
    default_theme := data.android.show_system_bars ? "@android:style/Theme.Material.NoActionBar" : "@android:style/Theme.Material.Light.NoActionBar.Fullscreen"
    theme := data.android.theme == "" ? default_theme : data.android.theme
    bars := data.android.show_system_bars ? "<meta-data android:name=\"org.kontur.showSystemBars\" android:value=\"true\"/>\n" : ""
    back := data.android.back_navigation ? " android:enableOnBackInvokedCallback=\"true\"".clone() : ""
    back_metadata := data.android.back_navigation ? "<meta-data android:name=\"org.kontur.backNavigation\" android:value=\"true\"/>" : ""
    return "{header}{features}{android_permissions(*data.android)}\n<application{icon} android:label=\"{xml(data.title)}\" android:hasCode=\"true\" android:allowBackup=\"false\" android:extractNativeLibs=\"true\" android:theme=\"{xml(theme)}\">\n{bars}<activity android:name=\"org.kontur.qet.kengine.Main\" android:launchMode=\"singleTask\" android:exported=\"true\"{back} android:screenOrientation=\"{data.android.orientation}\" android:configChanges=\"orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|screenLayout|density|uiMode|navigation|touchscreen|locale|layoutDirection|fontScale|colorMode|mcc|mnc\"><meta-data android:name=\"android.app.lib_name\" android:value=\"main\"/>{back_metadata}<intent-filter><action android:name=\"android.intent.action.MAIN\"/><category android:name=\"android.intent.category.LAUNCHER\"/></intent-filter>\n{android_opens(*data.android)}</activity><activity android:name=\"engine.Files\" android:exported=\"false\" android:theme=\"@android:style/Theme.Translucent.NoTitleBar\" android:configChanges=\"orientation|screenSize|smallestScreenSize|screenLayout|keyboardHidden|keyboard|density|uiMode\"/><receiver android:name=\"engine.Notify$Receiver\" android:exported=\"false\"/></application></manifest>"
}

fun android_write_manifest(data: *Manifest, path: &string) -> void or string {
    mkdir(os.path_dir(path))?
    write(path, android_manifest(*data))?
    if data.android.manifest_overlay_xml.len != 0 {
        source := "{path}.overlay-source.xml"
        write(&source, strings.join(data.android.manifest_overlay_xml, "\n"))?
        defer {
            _ = remove(&source)
        }
        return android_merge_overlay(&source, data.android.application_id, path)
    }
    return android_manifest_overlay(data.android.manifest_overlay, data.android.application_id, path)
}

fun android_dex_name(name: &string) -> bool {
    if name == "classes.dex" {
        return true
    }
    if !strings.starts(name, "classes") || !strings.ends(name, ".dex") || name.len <= 11 {
        return false
    }
    for index in 7..name.len - 4 {
        if name[index] < '0' || name[index] > '9' {
            return false
        }
    }
    return true
}

fun android_apk_stored_files(abi: &string, store_main_library: bool) -> list[string] {
    result: list[string] = {"resources.arsc"}
    if store_main_library {
        result.push("lib/{abi}/libmain.so")
    }
    return result
}

// Defer optimization to one combined LLVM module for large applications.
// Clang still verifies the generated IR. Explicitly verify both sides of the
// LLD optimization pipeline as well, even in an NDK built without assertions.
fun android_lto_flags(size: bool) -> list[string] {
    level := size ? "Os" : "O3"
    return {
        "--c-flag", "-flto=full",
        "--c-flag", "-O0",
        "--c-flag", "-Xclang",
        "--c-flag", "-disable-O0-optnone",
        "--c-flag", "-Xlinker",
        "--c-flag", "--lto-newpm-passes=verify,default<{level}>,verify"
    }
}

fun android_build(data: *Manifest, selected: *list[string], flags: *list[string]) -> void or string {
    if options.asan {
        return fail "Android ASan needs a separate device setup"
    }
    environment := clean_environment({"CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH"})?
    defer {
        _ = restore_environment(&environment)
    }
    ndk_path := android_ndk_root(options.android_sdk)
    if ndk_path == "" {
        return fail "Android NDK missing. Run kontur setup android"
    }
    saved_ndk := clean_environment({"ANDROID_NDK_HOME"})?
    defer {
        _ = restore_environment(&saved_ndk)
    }
    set_env("ANDROID_NDK_HOME", &ndk_path)?
    out := options.out.clone()
    tools := options.build_tools.clone()
    jar := options.android_jar.clone()
    signing_environment := android_signing_passwords()?
    defer {
        _ = restore_environment(&signing_environment)
    }
    // Validate the existing signing identity before downloads/native compilation.
    signing := android_signing_key(&out, data.android.signing_certificate_sha256, data.android.keystore, data.android.key_alias)?
    native_files := android_load_native_files(*data.android, options.android_arch)?
    if tools == "" && options.android_sdk != "" {
        aapt := latest("{options.android_sdk}/build-tools", "aapt2{suffix()}")?
        tools = (os.path_dir(&aapt)).clone()
    }
    if jar == "" && options.android_sdk != "" {
        jar = latest("{options.android_sdk}/platforms", "android.jar")?
    }
    if tools == "" || jar == "" {
        return fail "set ANDROID_HOME or --build-tools and --android-jar; ANDROID_NDK_HOME selects the NDK"
    }
    abi := options.android_arch == "arm64" ? "arm64-v8a" : "x86_64"
    store := store_android_prepare(data.store, abi, &out, options.update_sdk_lock)?
    tls: string
    if data.network.tls != "none" {
        tls = tls_android(options.android_arch, data.android.min_sdk, &out, data.optimize["android"])?
    }
    pdfium: string
    if android_library_selected(*data.android, "pdfium") {
        pdfium = bundle_library("android", options.android_arch, "pdfium", &out)?
    }
    mupdf: string
    if android_library_selected(*data.android, "mupdf") {
        mupdf = bundle_library("android", options.android_arch, "mupdf", &out)?
    }
    cad: string
    if android_library_selected(*data.android, "cad") {
        cad = bundle_library("android", options.android_arch, "cad", &out)?
    }
    library := "{out}/lib/{abi}/libmain.so"
    mkdir(os.path_dir(&library))?
    if options.package_only {
        header := read(&library)?
        if header.len < 20 || header[0] != 127 || header[1] != 'E' || header[2] != 'L' || header[3] != 'F' || header[4] != 2 || header[5] != 1 || get_le(&header, 18, 2) != (options.android_arch == "arm64" ? u64(183) : u64(62)) {
            return fail "libmain.so does not match the requested Android architecture"
        }
    } else {
        command: list[string] = { (options.compiler).clone(), "build-source", game_directory(), "--os", "android", "--arch", (options.android_arch).clone(), "--cc", "ndk", "--shared", "-Drenderer={options.renderer}"}
        append_flags(*command, *flags)
        if data.android.full_lto && !options.debug && !options.asan {
            lto := android_lto_flags(data.optimize["android"] == "size")
            append_flags(*command, *lto)
        }
        arch := options.android_arch == "arm64" ? "aarch64" : "x86_64"
        command.push("--c-flag")
        command.push("--target={arch}-linux-android{data.android.min_sdk}")
        command.push("-o")
        command.push((library).clone())
        run(*command)?
    }
    if !options.debug {
        ndk := env("ANDROID_NDK_HOME", env("ANDROID_NDK_ROOT"))
        strip := latest("{ndk}/toolchains/llvm/prebuilt", "bin/llvm-strip{suffix()}")?
        command: list[string] = {strip, "--strip-unneeded", (library).clone()}
        run(*command)?
    }
    packed: map[string, string]
    compact := data.android.pack_runtime && !options.debug && !options.asan
    entry_library := library.clone()
    if data.android.pack_runtime {
        entry_library = android_runtime(&library, &out, data.android.min_sdk, compact)?
    }
    if compact {
        packed["runtime.so"] = pack_library(&library, options.android_arch, true)?
    }
    if cad != "" {
        packed["libkonturcad.so"] = pack_library(&cad, options.android_arch, compact)?
    }
    if pdfium != "" {
        packed["libpdfium.so"] = pack_library(&pdfium, options.android_arch)?
    }
    if mupdf != "" {
        packed["libmupdf.so"] = pack_library(&mupdf, options.android_arch)?
    }
    manifest := "{out}/AndroidManifest.xml"
    android_write_manifest(*data, &manifest)?
    store_android_merge(&store, data.store, data.android.application_id, &manifest)?
    android_prepare_icon(*data.android, &out)?
    app_resources := project_path("platform/android/res", "kapp/android/res")
    if kind(&app_resources) == 2 {
        remove_tree("{out}/app-res")?
        files: list[string]
        walk(&app_resources, *files)?
        for file in &files {
            copy(file, "{out}/app-res/{file[app_resources.len + 1..]}")?
        }
    }
    resources := "{out}/resources.zip"
    unsigned := "{out}/unsigned.apk"
    compile: list[string] = {"{tools}/aapt2{suffix()}", "compile", "--dir", "{out}/res", "-o", (resources).clone()}
    run(*compile)?
    sdk_resources := store_android_resources(&store, &tools, &out)?
    remove_tree("{out}/store-generated")?
    link: list[string] = {"{tools}/aapt2{suffix()}", "link", "-I", (jar).clone(), "--manifest", manifest, "-R", resources, "-o", (unsigned).clone()}
    if options.android_bundle {
        link.push("--proto-format")
    }
    if kind(&app_resources) == 2 {
        app_archive := "{out}/app-res.zip"
        app_compile: list[string] = {"{tools}/aapt2{suffix()}", "compile", "--dir", "{out}/app-res", "-o", app_archive.clone()}
        run(*app_compile)?
        link.push("-R")
        link.push(app_archive)
    }
    for resource in &sdk_resources {
        link.push("-R")
        link.push((resource).clone())
    }
    store_android_link_flags(&store, *link, &out)
    run(*link)?
    classes := "{out}/classes"
    remove_tree(&classes)?
    mkdir(&classes)?
    javac := java_compile_command()?
    append_more(*javac, {"-encoding", "UTF-8", "-source", "8", "-target", "8", "-classpath", store_android_classpath(&store, &jar), "-d", (classes).clone()})
    if !options.debug {
        javac.push("-g:none")
    }
    if store.directory != "" {
        sources := store_android_sources(&store, data.store, &out)?
        append_flags(*javac, *sources)
    }
    entry := project_path("platform/android/Main.java", "kapp/android/Main.java")
    project_sources := android_project_sources(os.path_dir(&entry), android_billing(data.store))?
    append_flags(*javac, *project_sources)
    for name in &list[string] {
        "TextBox", "Device", "KeyboardDiagnostics", "Notify", "Files", "Documents", "CanvasAccessibility", "MusicFile", "AudioQuick"
    } {javac.push(engine_file("platform/android/{name}.java"))}
    if data.android.pack_runtime {
        javac.push(engine_file("platform/android/PackedMain.java"))
        javac.push("{out}/MainDigest.java")
    }
    run(*javac)?
    // SDK upgrades can cross DEX's method limit in either direction. Clear old
    // DEX files and package every new classesN.dex, including the primary one.
    previous := list_dir(&out)?
    for name in &previous {
        if android_dex_name(name) {
            remove("{out}/{name}")?
        }
    }
    rules := "{root}/platform/android/shrink.pro"
    shrink := !options.debug && kind(&rules) == 1
    compiler := shrink ? "com.android.tools.r8.R8" : "com.android.tools.r8.D8"
    d8: list[string] = {"java", "-cp", "{tools}/lib/d8.jar", compiler.clone(), options.debug ? "--debug" : "--release", "--min-api", "{data.android.min_sdk}", "--lib", jar, "--output", (out).clone()}
    if shrink {
        // Resources are packed separately, including merged service descriptors.
        append_more(*d8, {"--no-data-resources", "--pg-conf", rules})
        if store.directory != "" {
            for folder in &list_dir("{store.directory}/unpacked")? {
                consumer := "{store.directory}/unpacked/{folder}/proguard.txt"
                if kind(&consumer) == 1 {
                    append_more(*d8, {"--pg-conf", consumer})
                }
            }
        }
    }
    class_files: list[string]
    walk(&classes, *class_files)?
    for path in &class_files {
        if strings.ends(path, ".class") {
            d8.push((path).clone())
        }
    }
    store_android_d8(&store, *d8)
    run(*d8)?
    resource_bytes := read(&unsigned)?
    files := zip.read(&resource_bytes)?
    if kind("{out}/classes.dex") != 1 {
        return fail "Android compiler produced no classes.dex"
    }
    dex_files := list_dir(&out)?
    for name in &dex_files {
        if android_dex_name(name) {
            zip_add(*files, "{out}/{name}", name)?
        }
    }
    for relative in &selected {
        zip_add(*files, "{out}/assets/{relative}", "assets/{relative}")?
    }
    for name in &list[string] {
        "Inter-OFL.txt", "OpenGost-OFL.txt", "window-LICENSE.txt", "stb-LICENSE.txt", "nanosvg-LICENSE.txt"
    } {
        if name == "OpenGost-OFL.txt" && kind(source_path("assets/fonts/opengost-type-a.ttf")) != 1 && kind(source_path("assets/fonts/opengost-type-a-upright.ttf")) != 1 {
            continue
        }
        zip_add(*files, "{out}/{name}", "assets/{name}")?
    }
    for name in &list[string] {
        "ru-hyphenation-LICENSE.txt", "ru-hyphenation-NOTICE.txt"
    } {
        if kind("{out}/{name}") == 1 {
            zip_add(*files, "{out}/{name}", "assets/{name}")?
        }
    }
    zip_add(*files, &entry_library, "lib/{abi}/libmain.so")?
    if tls != "" {
        zip_add(*files, &tls, "lib/{abi}/libkontur_tls.so")?
        zip_add(*files, "{out}/mbedtls-LICENSE.txt", "assets/mbedtls-LICENSE.txt")?
    }
    for name, path in &packed {
        zip_add(*files, path, "assets/lib/{name}.kxz")?
    }
    license := "{out}/xz-LICENSE.txt"
    license_command: list[string] = {options.compiler.clone(), "self", "file", "vendor/xz/COPYING"}
    _ = capture(*license_command, &license)?
    zip_add(*files, &license, "assets/xz-LICENSE.txt")?
    if cad != "" {
        notices: list[string]
        prefix := "{out}/cad-licenses/"
        walk(strings.trim_suffix(&prefix, "/"), *notices)?
        for path in &notices {
            zip_add(*files, path, "assets/cad-licenses/{path[prefix.len..path.len]}")?
        }
    }
    if pdfium != "" {
        zip_add(*files, "{out}/pdfium-LICENSE.txt", "assets/pdfium-LICENSE.txt")?
    }
    if mupdf != "" {
        zip_add(*files, "{out}/mupdf-LICENSE.txt", "assets/mupdf-LICENSE.txt")?
    }
    store_android_package(&store, *files)?
    android_append_native_files(*files, *native_files)?
    if options.android_bundle {
        return android_finish_bundle(*files, *signing, &out, data.output_name)
    }
    stored := android_apk_stored_files(abi, data.android.store_main_library)
    for relative in &selected {
        if relative.ends(".xz") {
            stored.push("assets/{relative}")
        }
    }
    for name, _ in &packed {
        stored.push("assets/lib/{name}.kxz")
    }
    write(&unsigned, zip.write(&files, stored: &stored))?
    if (os.env("KONTUR_ANDROID_BEST_COMPRESSION") or "") == "1" {
        android_optimize_apk(&unsigned)?
    }
    aligned := "{out}/aligned.apk"
    align: list[string] = {"{tools}/zipalign{suffix()}", "-f", "-P", "16", "4", unsigned, (aligned).clone()}
    run(*align)?
    apk := "{out}/{artifact_stem(data.output_name)}.apk"
    sign: list[string] = {"java", "-jar", "{tools}/lib/apksigner.jar", "sign", "--ks", signing.path.clone(), "--ks-pass", "env:{ANDROID_STORE_PASSWORD_ENV}", "--key-pass", "env:{ANDROID_KEY_PASSWORD_ENV}", "--out", (apk).clone()}
    if signing.alias != "" {
        append_more(*sign, {"--ks-key-alias", signing.alias.clone()})
    }
    sign.push(aligned)
    run(*sign, echo: false)?
    verify: list[string] = {"java", "-jar", "{tools}/lib/apksigner.jar", "verify", "--verbose", (apk).clone()}
    run(*verify)?
    check: list[string] = {"{tools}/zipalign{suffix()}", "-c", "-P", "16", "4", (apk).clone()}
    run(*check)?
    fmt.println("APK: {apk}\nSigning certificate SHA-256: {signing.sha256}")
    return ok
}
