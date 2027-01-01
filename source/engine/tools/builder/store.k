// Store SDKs are explicit build inputs; ordinary games ship no billing SDK.
package builder

import "std:os"
import "std:strings"
import "std:json"
import "std:crypto"
import "std:zip"

struct StoreConfig {
    ink_version: string
    android, web, google_version, rustore_version, huawei_version, facebook_version: string
    rustore_app_id, rustore_scheme, huawei_app_id, lock_file: string
}

struct StoreFile {
    source, name: string
}

struct StorePlan {
    directory: string
    jars, resources, manifests, packages, merger: list[string]
    files: list[StoreFile]
}

fun store_keys() -> list[string] {
    return {
        "android.digital_ink_version", "stores.android", "stores.web", "stores.google_version", "stores.rustore_version", "stores.huawei_version", "stores.facebook_version", "stores.rustore_app_id", "stores.rustore_scheme", "stores.huawei_app_id", "stores.lock_file"
    }
}

file fun store_text(values: *map[string, Value], key, fallback: &string) -> string or string {
    if values.has(key) {
        return manifest_text(*values, key)
    }
    return ok fallback.clone()
}

file fun store_version(value: &string) -> bool {
    if value == "" || value.len > 100 || value == "latest" || strings.contains(value, "SNAPSHOT") {
        return false
    }
    for byte in &value {
        if !((byte >= '0' && byte <= '9') || (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z') || byte == '.' || byte == '-' || byte == '_') {
            return false
        }
    }
    return true
}

fun store_parse(values: *map[string, Value]) -> StoreConfig or string {
    out: StoreConfig
    out.ink_version = store_text(*values, "android.digital_ink_version", "")?
    if out.ink_version != "" && !store_version(out.ink_version) {
        return fail "android.digital_ink_version requires a pinned release"
    }
    out.android = store_text(*values, "stores.android", "none")?
    out.web = store_text(*values, "stores.web", "none")?
    out.google_version = store_text(*values, "stores.google_version", "8.0.0")?
    out.rustore_version = store_text(*values, "stores.rustore_version", "11.2.0")?
    out.huawei_version = store_text(*values, "stores.huawei_version", "6.16.6.305")?
    out.facebook_version = store_text(*values, "stores.facebook_version", "7.1")?
    out.rustore_app_id = store_text(*values, "stores.rustore_app_id", "")?
    out.rustore_scheme = store_text(*values, "stores.rustore_scheme", "")?
    out.huawei_app_id = store_text(*values, "stores.huawei_app_id", "")?
    out.lock_file = store_text(*values, "stores.lock_file", "store-sdk.lock")?
    android_choices: list[string] = {"none", "test", "google", "rustore", "huawei"}
    web_choices: list[string] = {"none", "test", "yandex", "facebook"}
    if !contains_arg(*android_choices, out.android) {
        return fail "stores.android: none, test, google, rustore or huawei"
    }
    if !contains_arg(*web_choices, out.web) {
        return fail "stores.web: none, test, yandex or facebook"
    }
    for version in &list[string] {
        (out.google_version).clone(), (out.rustore_version).clone(), (out.huawei_version).clone(), (out.facebook_version).clone()
    } {
        if !store_version(version) {
            return fail "store SDK versions must be pinned releases: {version}"
        }
    }
    if out.android == "rustore" {
        if out.rustore_app_id == "" || out.rustore_scheme == "" {
            return fail "RuStore requires stores.rustore_app_id and stores.rustore_scheme"
        }
        for byte in &out.rustore_app_id {
            if byte < '0' || byte > '9' {
                return fail "stores.rustore_app_id: numeric console application ID"
            }
        }
        for i in 0..out.rustore_scheme.len {
            b := out.rustore_scheme[i]
            if !((b >= 'a' && b <= 'z') || (i > 0 && ((b >= '0' && b <= '9') || b == '+' || b == '-' || b == '.'))) {
                return fail "stores.rustore_scheme: lowercase URI scheme"
            }
        }
    }
    if out.android == "huawei" {
        if out.huawei_app_id == "" {
            return fail "Huawei requires stores.huawei_app_id"
        }
        for byte in &out.huawei_app_id {
            if byte < '0' || byte > '9' {
                return fail "stores.huawei_app_id: numeric application ID"
            }
        }
    }
    if out.lock_file == "" || strings.starts(out.lock_file, "/") || strings.contains(out.lock_file, "\\") || strings.contains(out.lock_file, ":") {
        return fail "stores.lock_file: relative project path required"
    }
    for part in &strings.split(out.lock_file, "/") {
        if part == ".." || part == "." || part == "" {
            return fail "stores.lock_file must stay inside the project"
        }
    }
    return ok out
}

file fun store_java() -> string or string {
    value := which("java")
    if value == "" {
        return fail "Android store SDK delivery requires JDK 17+ (java and javac)"
    }
    return ok value
}

fun java_compile_command() -> list[string] or string {
    compiler := which("javac")
    if compiler != "" {
        return ok {compiler}
    }
    java := which("java")
    if java == "" {
        return fail "Android builds require JDK 17+ (java and its compiler)"
    }
    return ok {java, "com.sun.tools.javac.Main"}
}

file fun store_helper() -> string or string {
    source := engine_file("tools/builder/store/SdkTool.java")
    hash := digest(&source)?
    folder := "{cache_home()}/stores/helper-{hash}"
    if kind("{folder}/.complete") != 1 {
        mkdir(&folder)?
        command := java_compile_command()?
        append_more(*command, {"-encoding", "UTF-8", "-source", "17", "-target", "17", "-d", (folder).clone(), source})
        run(*command)?
        atomic_write("{folder}/.complete", &hash)?
    }
    return ok folder
}

file fun store_maven() -> string or string {
    // Verified against the Apache release's SHA-512 before pinning SHA-256.
    version := "3.9.11"
    expected := "0d7125e8c91097b36edb990ea5934e6c68b4440eef4ea96510a0f6815e7eeadb"
    folder := "{cache_home()}/stores/maven-{version}"
    home := "{folder}/apache-maven-{version}"
    marker := "{folder}/.verified"
    mkdir(&folder)?
    archive := "{folder}/apache-maven.zip"
    if kind(&archive) != 1 || (digest(&archive) or "") != expected {
        pending := "{archive}.{pid()}.next"
        defer {
            _ = remove(&pending)
        }
        command: list[string] = {"curl", "--fail", "--location", "--retry", "3", "--silent", "--show-error", "https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/{version}/apache-maven-{version}-bin.zip", "--output", (pending).clone()}
        run(*command)?
        actual := digest(&pending)?
        if actual != expected {
            return fail "Apache Maven archive checksum mismatch"
        }
        rename(&pending, &archive)?
    }
    encoded := read(&archive)?
    files := zip.read(&encoded)?
    total := 0
    for file in &files {
        if strings.starts(file.name, "/") || strings.contains(file.name, "\\") || strings.contains(file.name, ":") || !strings.starts(file.name, "apache-maven-{version}/") {
            return fail "unsafe Maven archive entry"
        }
        for part in &strings.split(file.name, "/") {
            if part == ".." {
                return fail "unsafe Maven archive traversal"
            }
        }
        total += file.data.len
        if total > 67108864 {
            return fail "Maven archive extraction limit"
        }
        target := "{folder}/{file.name}"
        if strings.ends(file.name, "/") {
            mkdir(&target)?
        }
        else {
            if kind(&target) != 1 || (digest(&target) or "") != crypto.hex(crypto.sha256(file.data)) {
                mkdir(os.path_dir(&target))?
                write(&target, file.data)?
            }
        }
    }
    atomic_write(&marker, expected)?
    return ok home
}

fun android_billing(config: &StoreConfig) -> bool = config.android != "" && config.android != "none" && config.android != "test"

fun store_android_prepare(config: &StoreConfig, abi, out: &string, update_lock: bool = false) -> StorePlan or string {
    if !android_billing(config) && config.ink_version == "" {
        return ok {}
    }
    java := store_java()?
    helper := store_helper()?
    maven := store_maven()?
    provider := android_billing(config) ? config.android.clone() : "none"
    version := provider == "none" ? "1" : config.android == "google" ? (config.google_version).clone() : config.android == "rustore" ? (config.rustore_version).clone() : (config.huawei_version).clone()
    folder := "{out}/store-sdk"
    mkdir(&folder)?
    args: list[string] = {java, "-cp", helper, "SdkTool", "prepare", maven, (folder).clone(), provider, version, (abi).clone(), "{root}/{config.lock_file}", update_lock ? "true" : "false", "{cache_home()}/stores/m2"}
    if config.ink_version != "" {
        args.push(config.ink_version.clone())
    }
    run(*args)?
    result: StorePlan
    data := read("{folder}/plan.json")?
    json.decode(data, *result)?
    return ok result
}

fun android_sign_bundle(source, target, key, expected, alias: &string) -> void or string {
    helper := store_helper()?
    java := store_java()?
    args: list[string] = {java, "-cp", helper, "SdkTool", "sign-bundle", source.clone(), target.clone(), key.clone(), expected.clone(), alias.clone()}
    return run(*args, echo: false)
}

fun android_optimize_apk(path: &string) -> void or string {
    helper := store_helper()?
    java := store_java()?
    args: list[string] = {java, "-cp", helper, "SdkTool", "optimize-apk", path.clone()}
    return run(*args)
}

fun android_manifest_overlay(overlay, application_id, manifest: &string) -> void or string {
    if overlay == "" {
        return ok
    }
    if !android_overlay_path_valid(overlay) {
        return fail "android.manifest_overlay: expected a safe relative XML path"
    }
    source := "{root}/{overlay}"
    if kind(&source) != 1 {
        return fail "Android manifest overlay missing: {source}"
    }
    return android_merge_overlay(&source, application_id, manifest)
}

fun android_merge_overlay(source, application_id, manifest: &string) -> void or string {
    helper := store_helper()?
    java := store_java()?
    merged := "{manifest}.overlay"
    args: list[string] = {java, "-cp", helper, "SdkTool", "overlay", manifest.clone(), source.clone(), merged.clone(), application_id.clone()}
    run(*args)?
    return rename(&merged, manifest)
}

fun store_android_merge(plan: &StorePlan, config: &StoreConfig, application_id, manifest: &string) -> void or string {
    if plan.directory == "" {
        return ok
    }
    helper := store_helper()?
    java := store_java()?
    libraries := "{plan.directory}/manifest-libraries.txt"
    write(&libraries, strings.join(plan.manifests, "\n"))?
    merged := "{manifest}.merged"
    args: list[string] = {java, "-cp", helper, "SdkTool", "merge", (plan.directory).clone(), (manifest).clone(), (merged).clone(), (config.android).clone(),
        config.android == "rustore" ? (config.rustore_app_id).clone() : (config.huawei_app_id).clone(), (config.rustore_scheme).clone(), (application_id).clone(), libraries}
    run(*args)?
    return rename(&merged, manifest)
}

fun store_android_resources(plan: &StorePlan, tools, out: &string) -> list[string] or string {
    result: list[string]
    for i in 0..plan.resources.len {
        archive := "{out}/store-resources-{i}.zip"
        command: list[string] = {"{tools}/aapt2{suffix()}", "compile", "--dir", (plan.resources[i]).clone(), "-o", (archive).clone()}
        run(*command)?
        result.push(archive)
    }
    return ok result
}

fun store_android_link_flags(plan: &StorePlan, link: *list[string], out: &string) {
    if plan.directory == "" {
        return
    }
    link.push("--auto-add-overlay")
    link.push("--java")
    link.push("{out}/store-generated")
    // Library R classes are linked from each AAR R.txt after aapt2.
    // --extra-packages duplicates every resource and changes styleable indexes.
}

fun store_android_classpath(plan: &StorePlan, android_jar: &string) -> string {
    parts: list[string] = { (android_jar).clone()}
    for jar in &plan.jars {
        parts.push((jar).clone())
    }
    return strings.join(&parts, host_os() == "windows" ? ";" : ":")
}

fun store_android_sources(plan: &StorePlan, config: &StoreConfig, out: &string) -> list[string] or string {
    if plan.directory == "" {
        return ok {}
    }
    java := store_java()?
    helper := store_helper()?
    resources: list[string] = {java, "-cp", helper, "SdkTool", "resources", (plan.directory).clone(), "{out}/store-generated", "{out}/AndroidManifest.xml"}
    run(*resources)?
    sources: list[string]
    if android_billing(config) {
        entry := project_path("platform/android/Main.java", "kapp/android/Main.java")
        main := read(android_launcher(os.path_dir(&entry)))?
        if !strings.contains(&main, "extends NativeActivity") {
            return fail "store SDK: unexpected Main superclass"
        }
        generated := "{out}/store-src/Main.java"
        mkdir(os.path_dir(&generated))?
        write(&generated, strings.replace(&main, "extends NativeActivity", "extends engine.Game"))?
        provider := config.android == "google" ? "PayGoogle" : config.android == "rustore" ? "PayRuStore" : "PayHuawei"
        sources = {generated, engine_file("platform/android/pay/Game.java"), engine_file("platform/android/pay/Pay.java"), engine_file("platform/android/pay/{provider}.java")}
    }
    generated_classes: list[string]
    walk("{out}/store-generated", *generated_classes)?
    for path in &generated_classes {
        if strings.ends(path, ".java") {
            sources.push((path).clone())
        }
    }
    return ok sources
}

fun store_android_d8(plan: &StorePlan, d8: *list[string]) {
    for jar in &plan.jars {
        d8.push((jar).clone())
    }
}

fun store_android_package(plan: &StorePlan, files: *list[zip.File]) -> void or string {
    for extra in &plan.files {
        data := read(extra.source)?
        for file in &files {
            if file.name == extra.name && file.data != data {
                return fail "game/SDK APK resource conflict: {extra.name}"
            }
        }
        zip_add(*files, extra.source, extra.name)?
    }
    return ok
}

fun store_web_html(config: &StoreConfig, html: &string) -> string or string {
    if config.web == "" || config.web == "none" || config.web == "test" {
        return ok html.clone()
    }
    marker := "</head>"
    if !strings.contains(html, marker) {
        return fail "web store SDK: HTML has no closing head"
    }
    script: string
    if config.web == "yandex" {
        script = "<script src=\"https://yandex.ru/games/sdk/v2\"></script><script>globalThis.engineYandex=typeof YaGames!==\"undefined\"?YaGames.init():Promise.reject(Error(\"Yandex SDK unavailable\"));let done=false;globalThis.engineStoreReady=()=>{{if(done)return;done=true;globalThis.engineYandex.then(s=>s.features?.LoadingAPI?.ready()).catch(e=>console.error(\"Yandex SDK:\",e));}};globalThis.engineYandex.catch(e=>console.error(\"Yandex SDK:\",e));</script>"
    } else {
        script = "<script src=\"https://connect.facebook.net/en_US/fbinstant.{config.facebook_version}.js\"></script><script>let shown;const firstFrame=new Promise(resolve=>shown=resolve);globalThis.engineStoreReady=()=>shown();globalThis.engineFacebook=typeof FBInstant!==\"undefined\"?Promise.all([FBInstant.initializeAsync(),firstFrame]).then(()=>FBInstant.startGameAsync()).then(()=>FBInstant):Promise.reject(Error(\"Facebook SDK unavailable\"));globalThis.engineFacebook.catch(e=>console.error(\"Facebook SDK:\",e));</script>"
    }
    return ok strings.replace(html, marker, "{script}\n{marker}")
}
