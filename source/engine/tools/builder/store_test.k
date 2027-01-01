package builder

import "std:strings"
import "std:zip"

@test fun store_defaults_ship_no_sdk_or_external_browser_script() -> void or string {
    values: map[string, Value]
    config := store_parse(*values)?
    assert(config.android == "none" && config.web == "none" && config.google_version == "8.0.0" && config.rustore_version == "11.2.0")
    plan := store_android_prepare(&config, "arm64-v8a", "/not-used")?
    assert(plan.jars.len == 0 && plan.files.len == 0 && plan.directory == "")
    html := "<html><head></head><body>game</body></html>"
    assert((store_web_html(&config, html)?) == html)
    return ok
}

@test fun store_settings_validate_pinned_versions_ids_schemes_and_lock_paths() -> void or string {
    valid := parse_toml("[stores]\nandroid='rustore'\nrustore_app_id='12345'\nrustore_scheme='org.example.game-pay'\nweb='facebook'\n")?
    config := store_parse(*valid)?
    assert(config.android == "rustore" && config.rustore_app_id == "12345")
    for text in &list[string] {
        "android='other'", "android=true", "web='other'", "google_version='latest'", "google_version='8.0-SNAPSHOT'",
        "google_version='../file'", "lock_file='../store.lock'", "lock_file='/tmp/lock'", "lock_file='C:/lock'",
        "android='rustore'", "android='huawei'", "android='rustore'\nrustore_app_id='123'\nrustore_scheme='Bad:scheme'",
        "android='huawei'\nhuawei_app_id='not numeric'"
    } {
        values := parse_toml("[stores]\n{text}\n")?
        switch result_value in store_parse(*values) {
        case fail:
            failure := result_value

        case ok:
            assert(false)
        }
    }
    return ok
}

@test fun browser_store_sdk_is_selected_explicitly_and_initialized() -> void or string {
    values := parse_toml("[stores]\nweb='yandex'\n")?
    config := store_parse(*values)?
    source := "<html><head></head><body></body></html>"
    yandex := store_web_html(&config, source)?
    assert(strings.contains(&yandex, "https://yandex.ru/games/sdk/v2") && strings.contains(&yandex, "engineYandex"))
    assert(!strings.contains(&yandex, "fbinstant") && strings.contains(&yandex, "engineStoreReady") && strings.contains(&yandex, "LoadingAPI"))
    config.web = "facebook"
    facebook := store_web_html(&config, source)?
    assert(strings.contains(&facebook, "fbinstant.7.1.js") && strings.contains(&facebook, "engineFacebook") && strings.contains(&facebook, "startGameAsync"))
    switch result_value_1 in store_web_html(&config, "<body>invalid host</body>") {
    case fail:
        bad := result_value_1

    case ok:
        assert(false)
    }

    return ok
}

@test fun sdk_apk_entries_preserve_resources_and_reject_conflicts() -> void or string {
    discover_root()?
    folder := "{root}/.build/store-package-test-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    file := "{folder}/service"
    write(&file, "engine.StoreFactory\n")?
    plan: StorePlan = {files: {{source: (file).clone(), name: "META-INF/services/provider"}}}
    files: list[zip.File] = {{name: "classes.dex", data: "DEX"}}
    store_android_package(&plan, *files)?
    assert(files.len == 2 && files[0].data == "DEX" && files[1].data == "engine.StoreFactory\n")
    store_android_package(&plan, *files)?
    assert(files.len == 2)
    write(&file, "different provider")?
    switch result_status in store_android_package(&plan, *files) {
    case fail:

    case ok:
        assert(false)
    }

    assert(files.len == 2 && files[1].data == "engine.StoreFactory\n")
    return ok
}

@test fun digital_ink_does_not_enable_billing_or_replace_the_launcher() -> void or string {
    values := parse_toml("[android]\ndigital_ink_version='19.0.0'\n")?
    config := store_parse(*values)?
    assert(!android_billing(&config) && config.ink_version == "19.0.0")
    invalid := parse_toml("[android]\ndigital_ink_version='latest'\n")?
    switch store_parse(*invalid) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}
