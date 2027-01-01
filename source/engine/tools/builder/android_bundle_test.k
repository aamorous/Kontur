package builder

import "std:strings"
import "std:zip"

@test fun apk_can_store_only_the_main_native_library_for_the_selected_abi() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    defaults := manifest_parse(&original)?
    assert(!defaults.android.store_main_library)
    enabled := manifest_parse(strings.replace(&original, "[android]", "[android]\nstore_main_library=true"))?
    disabled := manifest_parse(strings.replace(&original, "[android]", "[android]\nstore_main_library=false"))?
    assert(enabled.android.store_main_library && !disabled.android.store_main_library)
    switch manifest_parse(strings.replace(&original, "[android]", "[android]\nstore_main_library='true'")) {
    case fail:
    case ok:
        panic("accepted non-boolean store_main_library")
    }
    for abi in &list[string] {
        "arm64-v8a", "x86_64"
    } {
        stored := android_apk_stored_files(abi, enabled.android.store_main_library)
        assert(stored.len == 2 && stored[0] == "resources.arsc" && stored[1] == "lib/{abi}/libmain.so")
        assert(android_apk_stored_files(abi, defaults.android.store_main_library).len == 1)
        for name in &list[string] {
            "libmain.so", "libother.so"
        } {
            files: list[zip.File] = {{name: "lib/{abi}/{name}", data: strings.repeat("ELF test data", 512)}}
            before := zip.write(&files, stored: android_apk_stored_files(abi, false))
            after := zip.write(&files, stored: &stored)
            assert(get_le(&before, 8, 2) == 8 && get_le(&after, 8, 2) == (name == "libmain.so" ? u64(0) : u64(8)))
        }
    }
    return ok
}

@test fun android_aab_command_keeps_apk_defaults_and_accepts_server_manifest() -> void or string {
    discover_root()?
    saved := options.clone()
    defer {
        options = saved
    }
    args: list[string] = {"build", "aab", "--manifest", "server.manifest", "--android-arch", "x64", "--out", "bundle-output"}
    parse_options(*args)?
    assert(options.android_bundle && options.target == "android" && options.android_arch == "x64")
    assert(options.manifest == absolute("server.manifest") && options.out == absolute("bundle-output"))
    args = {"build", "aab"}
    parse_options(*args)?
    assert(options.android_bundle && strings.ends(options.out, "/qet-android-aab"))
    args = {"build", "android"}
    parse_options(*args)?
    assert(!options.android_bundle && options.target == "android" && options.out == "")
    args = {"build", "aab", "--run"}
    switch parse_options(*args) {
    case fail:
    case ok:
        panic("accepted direct AAB installation")
    }
    return ok
}

@test fun android_bundle_module_maps_dex_manifest_and_rejects_bad_layout() -> void or string {
    files: list[zip.File] = {{name: "AndroidManifest.xml", data: "proto"}, {name: "resources.pb", data: "resource"}, {name: "classes.dex", data: "dex"}, {name: "classes2.dex", data: "dex2"}, {name: "lib/arm64-v8a/libmain.so", data: "native"}, {name: "assets/data", data: "asset"}}
    result := android_bundle_module(*files)?
    assert(result.len == 6 && result[0].name == "manifest/AndroidManifest.xml" && result[2].name == "dex/classes.dex" && result[3].name == "dex/classes2.dex")
    assert(result[4].name == "lib/arm64-v8a/libmain.so" && result[5].data == "asset")
    for name in &list[string] {
        "", "/outside", "../outside", "a/../outside", "C:/outside", "a\\outside", "a//b", "resources.arsc", "dex/classes.dex"
    } {
        switch android_bundle_entry(name) {
        case fail:
        case ok:
            panic("accepted unsafe/incompatible bundle entry: {name}")
        }
    }
    files.push({name: "classes.dex", data: "duplicate"})
    switch android_bundle_module(*files) {
    case fail:
    case ok:
        panic("accepted duplicate bundle payload")
    }
    files = {{name: "AndroidManifest.xml", data: "proto"}, {name: "classes.dex", data: "dex"}}
    switch android_bundle_module(*files) {
    case fail:
    case ok:
        panic("accepted module without protobuf resources")
    }
    return ok
}

@test fun android_bundletool_cache_verifies_same_length_tampering() -> void or string {
    discover_root()?
    folder := "{root}/.build/bundletool-test-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    path := "{folder}/tool.jar"
    write(&path, "verified fixture")?
    expected := digest(&path)?
    android_verify_tool_file(&path, &expected, 16)?
    write(&path, "tampered fixture")?
    switch android_verify_tool_file(&path, &expected, 16) {
    case fail:
    case ok:
        panic("accepted tampered bundletool cache")
    }
    switch android_verify_tool_file(&path, &expected, 1) {
    case fail:
    case ok:
        panic("accepted incorrect bundletool size")
    }
    return ok
}
