package builder

import "std:fmt"
import "std:os"
import "std:strings"
import "std:crypto"

const ANDROID_STORE_PASSWORD_ENV = "KONTUR_ANDROID_KEYSTORE_PASSWORD"
const ANDROID_KEY_PASSWORD_ENV = "KONTUR_ANDROID_KEY_PASSWORD"

struct AndroidSigningKey {
    path, sha256, alias: string
}

// keytool's RFC output exports certificates only, never the private key. Decode
// the certificate rather than parsing localized keytool fingerprint messages.
fun android_certificate_sha256(source: &string) -> string or string {
    begin_marker := "-----BEGIN CERTIFICATE-----"
    end_marker := "-----END CERTIFICATE-----"
    first := strings.index(source, begin_marker) or return fail "Android signing: certificate was not exported"
    body := source[first + begin_marker.len..]
    end := strings.index(body, end_marker) or return fail "Android signing: incomplete exported certificate"
    if strings.contains(body[end + end_marker.len..], begin_marker) {
        return fail "Android signing: the keystore must contain exactly one signing certificate"
    }
    encoded: string
    for word in &strings.fields(body[0..end]) {
        encoded.push(word)
    }
    certificate := crypto.unbase64(&encoded)?
    if certificate.len == 0 {
        return fail "Android signing: empty exported certificate"
    }
    return ok crypto.hex(crypto.sha256(&certificate))
}

// The existing development key's passwords remain the default. Overrides are
// passed to Java by environment selectors, not echoed in process commands or
// build logs. Restore the caller's environment when packaging has finished.
fun android_signing_passwords() -> list[EnvironmentValue] or string {
    saved := clean_environment({ANDROID_STORE_PASSWORD_ENV.clone(), ANDROID_KEY_PASSWORD_ENV.clone()})?
    store_password := saved[0].existed ? saved[0].value.clone() : "android".clone()
    key_password := saved[1].existed ? saved[1].value.clone() : store_password.clone()
    switch reason in set_env(ANDROID_STORE_PASSWORD_ENV, &store_password) {
    case fail:
        _ = restore_environment(&saved)
        return fail reason
    case ok:
    }
    switch reason in set_env(ANDROID_KEY_PASSWORD_ENV, &key_password) {
    case fail:
        _ = restore_environment(&saved)
        return fail reason
    case ok:
    }
    return ok saved
}

fun android_keytool_command() -> list[string] or string {
    keytool := which("keytool")
    if keytool != "" {
        return ok {keytool, "-J-Duser.language=en", "-J-Duser.country=US"}
    }
    java := which("java")
    if java == "" {
        return fail "Android signing requires JDK 17+ keytool"
    }
    return ok {java, "-Duser.language=en", "-Duser.country=US", "sun.security.tools.keytool.Main"}
}

fun android_verified_signing_key(key, folder: &string, expected: &string = "", alias: &string = "") -> AndroidSigningKey or string {
    if expected != "" && !android_sha256_valid(expected) {
        return fail "Android signing: expected certificate SHA-256 must contain 64 hexadecimal digits"
    }
    if kind(key) != 1 {
        return fail "Android signing key missing: {key}. Restore the existing keystore or set KONTUR_ANDROID_KEYSTORE to it; a replacement key cannot update installed APKs"
    }
    mkdir(folder)?
    log := "{folder}/signing-certificate.txt"
    defer {
        _ = remove(&log)
    }
    // Fix the entry-type line's language; the certificate itself is decoded as
    // DER below. A certificate-only truststore cannot sign an APK.
    command := android_keytool_command()?
    append_more(*command, {"-list", "-rfc", "-keystore", key.clone(), "-storepass:env", ANDROID_STORE_PASSWORD_ENV.clone()})
    if alias != "" {
        append_more(*command, {"-alias", alias.clone()})
    }
    exported := capture(*command, &log)?
    if !strings.contains(&exported, "Entry type: PrivateKeyEntry") {
        return fail "Android signing: {key} contains no private key entry; restore the original signing keystore"
    }
    actual := android_certificate_sha256(&exported)?
    if expected != "" && actual != strings.to_lower(expected) {
        return fail "Android signing certificate mismatch in {key}: expected {strings.to_lower(expected)}, found {actual}. Restore the original signing keystore; refusing to create an incompatible APK"
    }
    return ok {path: key.clone(), sha256: actual, alias: alias.clone()}
}

fun android_signing_key(folder: &string, expected: &string = "", path: &string = "", alias: &string = "") -> AndroidSigningKey or string {
    configured := env("KONTUR_ANDROID_KEYSTORE")
    if configured == "" && path == "@debug" {
        configured = android_debug_key()?
        fmt.println("Development APK signed with @debug. Use your own keystore for distribution.")
    } else if configured == "" && path != "" {
        configured = os.path_join(root, path).clone()
    }
    key := configured == "" ? project_path("platform/android/kontur.keystore", "platform/android/kontur.keystore") : absolute(&configured)
    if configured == "" && os.path_base(root) == "voxel" && kind(&key) != 1 && kind("{root}/.cache/android/voxel-debug.keystore") == 1 {
        key = "{root}/.cache/android/voxel-debug.keystore"
    }
    return android_verified_signing_key(&key, folder, expected, alias)
}
