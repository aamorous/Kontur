package builder

import "std:crypto"
import "std:strings"

@test fun android_certificate_parser_handles_rfc_whitespace_and_rejects_ambiguous_keys() -> void or string {
    data := "certificate fixture bytes"
    encoded := crypto.base64(data)
    source := "Keystore provider: fixture\r\n-----BEGIN CERTIFICATE-----\r\n  {encoded[0..8]}\r\n{encoded[8..]}\r\n-----END CERTIFICATE-----\r\n"
    fingerprint := android_certificate_sha256(&source)?
    assert(fingerprint == crypto.hex(crypto.sha256(data)))
    for broken in &list[string] {
        "", "-----BEGIN CERTIFICATE-----", "-----BEGIN CERTIFICATE-----\n-----END CERTIFICATE-----",
        "-----BEGIN CERTIFICATE-----\nnot valid base64!\n-----END CERTIFICATE-----",
        "{source}{source}"
    } {
        switch android_certificate_sha256(broken) {
        case fail:
        case ok:
            panic("accepted incomplete or ambiguous signing certificate")
        }
    }
    return ok
}

@test fun android_signing_uses_existing_private_key_across_clean_output_folders() -> void or string {
    discover_root()?
    folder := "{root}/.internal/.signing-test-{pid()}"
    _ = remove_tree(&folder)
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    original := clean_environment({ANDROID_STORE_PASSWORD_ENV.clone(), ANDROID_KEY_PASSWORD_ENV.clone(), "KONTUR_ANDROID_KEYSTORE"})?
    defer {
        _ = restore_environment(&original)
    }
    // Temporary fixtures do not inherit a caller's release-key passwords.
    set_env(ANDROID_STORE_PASSWORD_ENV, "temporary-test-password")?
    passwords := android_signing_passwords()?
    defer {
        _ = restore_environment(&passwords)
    }
    previous_exit := exit_status
    defer {
        exit_status = previous_exit
    }
    key := "{folder}/original.keystore"
    command := android_keytool_command()?
    append_more(*command, {"-genkeypair", "-keystore", key.clone(), "-storepass:env", ANDROID_STORE_PASSWORD_ENV.clone(),
        "-keypass:env", ANDROID_KEY_PASSWORD_ENV.clone(), "-alias", "fixture", "-dname", "CN=Temporary Signing Test", "-keyalg", "RSA", "-validity", "1"})
    _ = capture(*command, "{folder}/key-generation.txt")?
    der := "{folder}/certificate.der"
    export_args := android_keytool_command()?
    append_more(*export_args, {"-exportcert", "-alias", "fixture", "-keystore", key.clone(),
        "-storepass:env", ANDROID_STORE_PASSWORD_ENV.clone(), "-file", der.clone()})
    _ = capture(*export_args, "{folder}/certificate-export.txt")?
    expected := digest(&der)?
    before := digest(&key)?
    for output in &list[string] {
        "first", "second"
    } {
        path := "{folder}/{output}"
        selected := android_verified_signing_key(&key, &path)?
        assert(selected.path == key && selected.sha256 == expected)
        assert(kind("{path}/debug.keystore") == 0 && kind("{path}/signing-certificate.txt") == 0)
        assert((digest(&key)?) == before)
        _ = remove_tree(&path)?
    }
    set_env("KONTUR_ANDROID_KEYSTORE", &key)?
    selected := android_signing_key("{folder}/configured")?
    assert(selected.path == key && selected.sha256 == expected)
    pinned := android_signing_key("{folder}/pinned", strings.to_upper(&expected))?
    assert(pinned.path == key && pinned.sha256 == expected)
    for wrong in &list[string] {
        strings.repeat("0", 64), "not-a-sha256"
    } {
        switch result_value in android_verified_signing_key(&key, "{folder}/wrong-pin", wrong) {
        case fail:
            message := result_value
            assert(strings.contains(&message, "SHA-256") || strings.contains(&message, "certificate mismatch"))
        case ok:
            panic("accepted an invalid or mismatched certificate pin")
        }
    }
    assert(kind("{folder}/wrong-pin/signing-certificate.txt") == 0 && (digest(&key)?) == before)
    switch result_value_1 in android_verified_signing_key("{folder}/missing.keystore", "{folder}/missing-output") {
    case fail:
        message := result_value_1
        assert(strings.contains(&message, "key missing"))
    case ok:
        panic("created a replacement key for a missing signer")
    }
    assert(kind("{folder}/missing-output") == 0 && kind("{folder}/missing.keystore") == 0)
    set_env(ANDROID_STORE_PASSWORD_ENV, "incorrect-test-password")?
    switch android_verified_signing_key(&key, "{folder}/wrong-password") {
    case fail:
    case ok:
        panic("accepted the wrong keystore password")
    }
    set_env(ANDROID_STORE_PASSWORD_ENV, "temporary-test-password")?
    truststore := "{folder}/certificate-only.keystore"
    import_args := android_keytool_command()?
    append_more(*import_args, {"-importcert", "-noprompt", "-alias", "trusted", "-keystore", truststore.clone(),
        "-storepass:env", ANDROID_STORE_PASSWORD_ENV.clone(), "-file", der.clone()})
    _ = capture(*import_args, "{folder}/certificate-import.txt")?
    switch result_value_2 in android_verified_signing_key(&truststore, "{folder}/truststore-output", &expected) {
    case fail:
        message := result_value_2
        assert(strings.contains(&message, "no private key entry"))
    case ok:
        panic("accepted a certificate-only truststore as an APK signing key")
    }
    assert(kind("{folder}/wrong-password/signing-certificate.txt") == 0)
    assert(kind("{folder}/truststore-output/signing-certificate.txt") == 0)
    assert((digest(&key)?) == before)
    return ok
}

@test fun android_signing_password_defaults_restore_caller_environment() -> void or string {
    original := clean_environment({ANDROID_STORE_PASSWORD_ENV.clone(), ANDROID_KEY_PASSWORD_ENV.clone()})?
    defer {
        _ = restore_environment(&original)
    }
    set_env(ANDROID_STORE_PASSWORD_ENV, "temporary-test-password")?
    saved := android_signing_passwords()?
    assert(env(ANDROID_STORE_PASSWORD_ENV) == "temporary-test-password")
    assert(env(ANDROID_KEY_PASSWORD_ENV) == "temporary-test-password")
    restore_environment(&saved)?
    assert(env(ANDROID_STORE_PASSWORD_ENV) == "temporary-test-password" && env(ANDROID_KEY_PASSWORD_ENV) == "")
    set_env(ANDROID_KEY_PASSWORD_ENV, "separate-test-password")?
    overridden := android_signing_passwords()?
    assert(env(ANDROID_KEY_PASSWORD_ENV) == "separate-test-password")
    restore_environment(&overridden)?
    assert(env(ANDROID_KEY_PASSWORD_ENV) == "separate-test-password")
    return ok
}
