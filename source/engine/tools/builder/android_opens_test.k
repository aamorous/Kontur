package builder

import "std:strings"

@test fun android_open_formats_include_freecad_archive_and_cad_mime_aliases() -> void or string {
    data: Android = {opens: {"shcm", "qet", "FCStd", "step", "stp", "ifc", "obj", "stl", "glb", "gltf", "pdf", "svg", "dxf", "zip", "xz", "tar", "txz"}}
    source := android_opens(*data)
    for mime in &list[string] {
        "application/vnd.kontur.project", "application/x-freecad", "application/vnd.freecad", "model/step", "application/x-stp", "model/ifc", "model/obj", "model/stl", "model/gltf-binary", "model/gltf+json", "application/pdf", "image/svg+xml", "image/vnd.dxf", "application/zip", "application/x-zip-compressed", "application/x-xz", "application/x-tar", "application/x-xz-compressed-tar"
    } {
        assert(strings.contains(&source, "android:mimeType=\"{mime}\""))
    }
    assert(strings.contains(&source, "android.intent.action.VIEW") && strings.contains(&source, "android.intent.action.SEND"))
    assert(strings.contains(&source, "android:scheme=\"content\"") && strings.contains(&source, "android:scheme=\"file\""))
    assert(!strings.contains(&source, "image/png") && !strings.contains(&source, "image/jpeg") && !strings.contains(&source, "*/*"))
    proof := env("KONTUR_ANDROID_MANIFEST_PROOF")
    if proof != "" {
        write(&proof, "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"org.kontur.associationtest\"><uses-sdk android:minSdkVersion=\"29\" android:targetSdkVersion=\"35\"/><application><activity android:name=\".Main\" android:exported=\"true\">{source}</activity></application></manifest>")?
    }
    return ok
}

@test fun android_document_associations_keep_suffixes_and_generic_provider_types_separate() {
    data: Android = {opens: {".FCStd", "ZIP", "xz", "FCSTD", "step", "stp"}}
    source := android_opens(*data)
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\.FCStd\""))
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\.zip\""))
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\.XZ\""))
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\..*\\\\.fcstd\""))
    assert(strings.contains(&source, "application/octet-stream") && strings.contains(&source, "text/plain"))
    assert(!strings.contains(&source, "android:host=\"*\"/><data android:mimeType"))
    assert(!strings.contains(&source, "MANAGE_EXTERNAL_STORAGE") && !strings.contains(&source, "READ_MEDIA"))
}

@test fun android_empty_or_invalid_open_extensions_create_no_broad_uri_handler() {
    data: Android
    assert(android_opens(*data) == "")
    data.opens = {"", ".", "../pdf", "a/b", "\"/><action", "two words", "overlylongfileextension"}
    assert(android_opens(*data) == "")
    assert(android_open_extension(".OBJ") == "obj")
    assert(android_open_extension("FCStd") == "fcstd")
}

@test fun digit_leading_model_extensions_are_not_program_identifiers() {
    assert(!identifier("3mf") && android_extension_valid("3mf") && !android_extension_valid(".3mf"))
    assert(android_open_extension(".3MF") == "3mf")
    for bad in &list[string] {
        "3.mf", "../3mf", "3-mf", "3/mf", "3mf*"
    } {
        assert(android_open_extension(bad) == "")
    }
    data: Android = {opens: {"3mf", "PLY"}}
    source := android_opens(*data)
    assert(strings.contains(&source, "android:mimeType=\"model/3mf\""))
    assert(strings.contains(&source, "android:mimeType=\"model/ply\""))
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\.3MF\""))
    assert(strings.contains(&source, "android:pathPattern=\".*\\\\.ply\""))
}
