package builder

import "std:strings"

file fun android_config_fixture(extra: &string = "") -> Manifest or string {
    discover_root()?
    source := read(engine_file("tools/builder/testdata/game.manifest"))?
    return manifest_parse(strings.replace(&source, "[android]", "[android]\n{extra}"))
}

@test fun android_project_defaults_and_explicit_configuration() -> void or string {
    data := android_config_fixture()?
    assert(data.android.orientation == "fullUser" && data.android.extra_permissions.len == 0)
    assert(data.android.signing_certificate_sha256 == "" && data.android.manifest_overlay == "")
    assert(data.android.theme == "")
    assert(data.android.libs.len == 2 && android_library_selected(*data.android, "cad") && android_library_selected(*data.android, "pdfium"))
    source := android_manifest(*data)
    assert(strings.contains(&source, "screenOrientation=\"fullUser\""))
    assert(strings.contains(&source, "android.permission.INTERNET"))
    assert(!strings.contains(&source, "REQUEST_INSTALL_PACKAGES"))
    assert(strings.contains(&source, "android:theme=\"@android:style/Theme.Material.Light.NoActionBar.Fullscreen\""))
    themed := android_config_fixture("theme='@android:style/Theme.Black.NoTitleBar.Fullscreen'")?
    assert(themed.android.theme == "@android:style/Theme.Black.NoTitleBar.Fullscreen")
    assert(strings.contains(android_manifest(*themed), "android:theme=\"@android:style/Theme.Black.NoTitleBar.Fullscreen\""))
    configured := android_config_fixture("orientation='sensorLandscape'\nextra_permissions=['android.permission.REQUEST_INSTALL_PACKAGES','android.permission.INTERNET']\nlibs=[]\nsigning_certificate_sha256='AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899'\nmanifest_overlay='kapp/android/manifest-overlay.xml'")?
    assert(configured.android.libs.len == 0 && !android_library_selected(*configured.android, "cad"))
    assert(configured.android.signing_certificate_sha256 == "aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899")
    source = android_manifest(*configured)
    assert(strings.contains(&source, "screenOrientation=\"sensorLandscape\""))
    assert(strings.contains(&source, "android.permission.REQUEST_INSTALL_PACKAGES"))
    assert(strings.split(&source, "android.permission.INTERNET").len == 2)
    viewer := android_config_fixture("libs=['cad','mupdf']\nfull_lto=true")?
    assert(!data.android.full_lto && viewer.android.full_lto)
    size := android_lto_flags(true)
    speed := android_lto_flags(false)
    assert(size[size.len - 1] == "--lto-newpm-passes=verify,default<Os>,verify")
    assert(speed[speed.len - 1] == "--lto-newpm-passes=verify,default<O3>,verify")
    assert(android_library_selected(*viewer.android, "mupdf") && !android_library_selected(*viewer.android, "pdfium"))
    single := android_config_fixture("libs=['pdfium']")?
    assert(!android_library_selected(*single.android, "cad") && android_library_selected(*single.android, "pdfium"))
    return ok
}

@test fun android_default_permissions_can_be_disabled() -> void or string {
    offline := android_config_fixture("default_permissions=false")?
    assert(!strings.contains(android_manifest(*offline), "<uses-permission"))

    explicit := android_config_fixture("default_permissions=false\nextra_permissions=['android.permission.VIBRATE']")?
    assert(android_permissions(*explicit.android) == "<uses-permission android:name=\"android.permission.VIBRATE\"/>")
    return ok
}

@test fun android_visible_bars_are_opt_in() -> void or string {
    normal := android_config_fixture("show_system_bars=true")?
    source := android_manifest(*normal)
    assert(strings.contains(&source, "android:theme=\"@android:style/Theme.Material.NoActionBar\""))
    assert(strings.contains(&source, "<meta-data android:name=\"org.kontur.showSystemBars\" android:value=\"true\"/>"))
    assert(!strings.contains(&source, "Fullscreen"))
    custom := android_config_fixture("show_system_bars=true\ntheme='@style/Window'")?
    assert(strings.contains(android_manifest(*custom), "android:theme=\"@style/Window\""))
    original := android_config_fixture()?
    assert(!strings.contains(android_manifest(*original), "org.kontur.showSystemBars"))
    return ok
}

@test fun android_back_navigation_is_opt_in_for_the_launcher() -> void or string {
    flag := "android:enableOnBackInvokedCallback=\"true\""
    metadata := "<meta-data android:name=\"org.kontur.backNavigation\" android:value=\"true\"/>"
    enabled := android_config_fixture("back_navigation=true")?
    source := android_manifest(*enabled)
    assert(strings.contains(&source, "android:exported=\"true\" {flag} android:screenOrientation"))
    assert(strings.contains(&source, "android:name=\"android.app.lib_name\" android:value=\"main\"/>{metadata}<intent-filter>"))
    for setting in & {
        "", "back_navigation=false"
    } {
        disabled := android_config_fixture(setting)?
        source = android_manifest(*disabled)
        assert(!strings.contains(&source, flag) && !strings.contains(&source, "org.kontur.backNavigation"))
    }
    return ok
}

@test fun android_project_configuration_rejects_invalid_values() -> void or string {
    for extra in &list[string] {
        "orientation='diagonal'", "orientation=''", "orientation=true",
        "default_permissions='false'", "default_permissions=[]", "show_system_bars=1",
        "theme=true", "theme='Theme.Black'", "theme='@style/'", "theme='@style/../outside'", "theme='@style/Bad<name'",
        "extra_permissions='android.permission.WAKE_LOCK'", "extra_permissions=[1]",
        "extra_permissions=['WAKE_LOCK']", "extra_permissions=['android..WAKE_LOCK']",
        "extra_permissions=['android.permission.BAD<name']", "extra_permissions=['android.permission.WAKE_LOCK','android.permission.WAKE_LOCK']",
        "signing_certificate_sha256=true", "signing_certificate_sha256='bad'",
        "signing_certificate_sha256='{strings.repeat("a", 63)}'", "signing_certificate_sha256='{strings.repeat("a", 65)}'",
        "signing_certificate_sha256='{strings.repeat("g", 64)}'", "signing_certificate_sha256=' {strings.repeat("a", 64)}'",
        "full_lto='yes'", "libs='cad'", "libs=[1]", "libs=['unknown']", "libs=['cad','cad']",
        "manifest_overlay=true", "manifest_overlay='../outside.xml'", "manifest_overlay='/outside.xml'",
        "manifest_overlay='C:/outside.xml'", "manifest_overlay='kapp/../outside.xml'", "manifest_overlay='kapp//extra.xml'",
        "manifest_overlay='kapp/*.xml'", "manifest_overlay='kapp/extra.txt'"
    } {
        switch android_config_fixture(extra) {
        case fail:
        case ok:
            panic("accepted invalid Android project configuration: {extra}")
        }
    }
    return ok
}

@test fun android_empty_icon_clears_reused_resources_and_sources_are_sorted() -> void or string {
    discover_root()?
    folder := "{root}/.build/android-config-test-{pid()}"
    mkdir("{folder}/java/nested")?
    defer {
        _ = remove_tree(&folder)
    }
    data := android_config_fixture()?
    source := android_manifest(*data)
    assert(strings.contains(&source, "android:icon=\"@drawable/icon\""))
    data.android.icon = ""
    assert(!strings.contains(android_manifest(*data), "android:icon="))
    icon := "{folder}/res/drawable-nodpi/icon.png"
    mkdir("{folder}/res/drawable-nodpi")?
    write(&icon, "stale fixture")?
    android_prepare_icon(*data.android, &folder)?
    assert(kind(&icon) == 0 && kind("{folder}/res") == 2)
    for name in &list[string] {
        "Z.java", "Main.java", "A.java", "ignored.txt", "nested/Ignored.java"
    } {
        write("{folder}/java/{name}", "fixture")?
    }
    mkdir("{folder}/java/directory.java")?
    assert(android_launcher("{folder}/java") == "{folder}/java/Main.java")
    sources := android_project_sources("{folder}/java")?
    assert(sources.len == 3 && sources[0] == "{folder}/java/A.java" && sources[1] == "{folder}/java/Main.java" && sources[2] == "{folder}/java/Z.java")
    sources = android_project_sources("{folder}/java", true)?
    assert(sources.len == 2 && sources[0] == "{folder}/java/A.java" && sources[1] == "{folder}/java/Z.java")
    return ok
}

@test fun android_plain_engine_app_uses_shared_launcher() -> void or string {
    discover_root()?
    sources := android_project_sources("{root}/.internal/missing-app-java")?
    assert(sources.len == 1 && sources[0] == engine_file("platform/android/Main.java"))
    assert(android_launcher("{root}/.internal/missing-app-java") == sources[0])
    text := read(sources[0])?
    assert(strings.contains(&text, "extends NativeActivity") && strings.contains(&text, "System.loadLibrary(\"main\")"))
    assert((android_project_sources("{root}/.internal/missing-app-java", true)?).len == 0)
    return ok
}

@test fun web_plain_engine_shell_escapes_title_and_loads_the_native_output() {
    text := web_application_html("Editor <test> & demo")
    assert(strings.contains(&text, "Editor &lt;test&gt; &amp; demo"))
    assert(strings.contains(&text, "src=\"qet.js\""))
    assert(!strings.contains(&text, "cad-worker") && !strings.contains(&text, "kapp/web"))
}
