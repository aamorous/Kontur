package builder

import "std:strings"
import "std:os"
import "std:zip"
import "std:fmt"

// Official google/bundletool 1.18.3 release asset, including its published digest.
const BUNDLETOOL_VERSION = "1.18.3"
const BUNDLETOOL_SHA256 = "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29"
const BUNDLETOOL_BYTES = 32520401

fun android_verify_tool_file(path, expected: &string, bytes: int) -> void or string {
    if kind(path) != 1 || is_link(path) || file_size(path) != bytes {
        return fail "invalid bundletool cache size/type: {path}"
    }
    if (digest(path)?) != expected {
        return fail "bundletool SHA-256 mismatch: {path}"
    }
    return ok
}

fun android_bundletool() -> string or string {
    folder := "{cache_home()}/android/bundletool/{BUNDLETOOL_SHA256}"
    jar := "{folder}/bundletool.jar"
    if kind(&jar) != 0 {
        android_verify_tool_file(&jar, BUNDLETOOL_SHA256, BUNDLETOOL_BYTES)?
        return ok jar
    }
    mkdir(&folder)?
    pending := "{folder}/download-{pid()}.jar"
    defer {
        _ = remove(&pending)
    }
    curl := which("curl")
    if curl == "" {
        return fail "bundletool cold cache requires curl; restore a verified cache or install curl"
    }
    download: list[string] = {curl, "--fail", "--location", "--retry", "3", "--proto", "=https", "--tlsv1.2", "--silent", "--show-error", "--output", pending.clone(), "https://github.com/google/bundletool/releases/download/{BUNDLETOOL_VERSION}/bundletool-all-{BUNDLETOOL_VERSION}.jar"}
    run(*download)?
    android_verify_tool_file(&pending, BUNDLETOOL_SHA256, BUNDLETOOL_BYTES)?
    switch reason in rename(&pending, &jar) {
    case ok:
    case fail:
        if kind(&jar) != 1 {
            return fail reason
        }
    }
    android_verify_tool_file(&jar, BUNDLETOOL_SHA256, BUNDLETOOL_BYTES)?
    return ok jar
}

fun android_bundle_entry(name: &string) -> string or string {
    if name == "" || strings.starts(name, "/") || strings.contains(name, "\\") || strings.contains(name, ":") {
        return fail "unsafe Android bundle entry"
    }
    for part in &strings.split(name, "/") {
        if part == "" || part == "." || part == ".." {
            return fail "unsafe Android bundle entry"
        }
    }
    for c in &name {
        if c < 32 {
            return fail "unsafe Android bundle entry"
        }
    }
    if name == "AndroidManifest.xml" {
        return ok "manifest/AndroidManifest.xml"
    }
    if android_dex_name(name) {
        return ok "dex/{name}"
    }
    if name == "resources.pb" || strings.starts(name, "res/") || strings.starts(name, "assets/") || strings.starts(name, "lib/") {
        return ok name.clone()
    }
    if name == "resources.arsc" || strings.starts(name, "manifest/") || strings.starts(name, "dex/") || strings.starts(name, "root/") {
        return fail "unsupported Android bundle entry: {name}"
    }
    return ok "root/{name}"
}

fun android_bundle_module(files: *list[zip.File]) -> list[zip.File] or string {
    result: list[zip.File]
    seen: map[string, bool]
    for file in &files {
        name := android_bundle_entry(file.name)?
        if seen.has(name) {
            return fail "duplicate Android bundle entry: {name}"
        }
        seen[name.clone()] = true
        result.push({name: name, data: file.data.clone()})
    }
    if !seen.has("manifest/AndroidManifest.xml") || !seen.has("resources.pb") || !seen.has("dex/classes.dex") {
        return fail "Android bundle module requires protobuf manifest/resources and primary DEX"
    }
    return ok result
}

fun android_finish_bundle(files: *list[zip.File], signing: *AndroidSigningKey, out, name: &string) -> void or string {
    tool := android_bundletool()?
    module := android_bundle_module(*files)?
    base := "{out}/base.zip"
    unsigned := "{out}/unsigned.aab"
    signed := "{out}/{artifact_stem(name)}.aab"
    pending := "{out}/signed.aab"
    write(&base, zip.write(&module))?
    build: list[string] = {"java", "-jar", tool.clone(), "build-bundle", "--modules={base}", "--output={unsigned}", "--overwrite"}
    run(*build)?
    android_sign_bundle(&unsigned, &pending, signing.path, signing.sha256, signing.alias)?
    validate: list[string] = {"java", "-jar", tool.clone(), "validate", "--bundle={pending}"}
    run(*validate)?
    rename(&pending, &signed)?
    fmt.println("AAB: {signed}\nSigning certificate SHA-256: {signing.sha256}")
    return ok
}
