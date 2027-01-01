package assets

import "std:json"
import "std:crypto"
import "std:os"
import "std:time"

file fun catalog_fixture() -> Catalog or string {
    document: Document = {format: "kontur-assets-v1", version: 1, entries: {
        {
            name: "levels/ёж.bin", size: 5, sha256: crypto.hex(crypto.sha256("gold\0")), late: true
        },
        {
            name: "images/ui/a.png", size: 5, sha256: crypto.hex(crypto.sha256("pixel"))
        },
        {
            name: "empty", sha256: crypto.hex(crypto.sha256(""))
        },
    }}
    return decode_catalog(json.encode(document))
}

@test fun catalog_names_groups_globs_and_integrity() -> void or string {
    catalog := catalog_fixture()?
    assert(count(&catalog) == 3)
    all := names(&catalog)
    assert(all.len == 3)
    images := names(&catalog, "**/*.png")
    assert(images.len == 1 && images[0] == "images/ui/a.png")
    nested := names(&catalog, "images/*/*.png")
    assert(nested.len == 1)
    shallow := names(&catalog, "images/*.png")
    assert(shallow.len == 0)
    level := group(&catalog, "levels")
    assert(level.len == 1 && level[0] == "levels/ёж.bin")
    invalid := group(&catalog, "../levels")
    assert(invalid.len == 0)
    folders := groups(&catalog)
    assert(folders.len == 2 && folders[0] == "levels" && folders[1] == "images")
    entry := find(&catalog, "levels/ёж.bin") or return fail "missing entry"
    assert(entry.size == 5 && entry.late)
    entry.name = "different owner"
    assert(find(&catalog, "levels/ёж.bin") != none)
    verify(&catalog, "levels/ёж.bin", "gold\0")?
    verify(&catalog, "empty", "")?
    switch result_status in verify(&catalog, "levels/ёж.bin", "goldX") {
    case fail:

    case ok:
        assert(false)
    }

    switch result_status1 in verify(&catalog, "absent", "") {
    case fail:

    case ok:
        assert(false)
    }

    located := locator(&catalog, "levels/ёж.bin")?
    when build.os == "web" {
        assert(located == "assets/levels/%D1%91%D0%B6.bin")
    }
    else {
        assert(located == "levels/ёж.bin")
    }
    switch result_value in locator(&catalog, "absent") {
    case fail:
        missing := result_value

    case ok:
        assert(false)
    }

    return ok
}

@test fun catalog_rejects_invalid_or_ambiguous_metadata() -> void or string {
    document: Document = {format: "kontur-assets-v1", version: 1, entries: {{name: "good", sha256: crypto.hex(crypto.sha256(""))}}}
    for name in &list[string] {
        "../outside", "/root", "a\\b", "a//b", "a/./b", "C:evil", "nul\0", CATALOG.clone()
    } {
        document.entries[0].name = name.clone()
        switch result_value_1 in decode_catalog(json.encode(document)) {
        case fail:
            bad := result_value_1

        case ok:
            assert(false)
        }
    }
    document.entries[0].name = "good"
    document.entries[0].sha256 = "wrong"
    switch result_value_2 in decode_catalog(json.encode(document)) {
    case fail:
        bad_hash := result_value_2

    case ok:
        assert(false)
    }

    document.entries[0].sha256 = crypto.hex(crypto.sha256(""))
    document.entries[0].size = -1
    switch result_value_3 in decode_catalog(json.encode(document)) {
    case fail:
        negative := result_value_3

    case ok:
        assert(false)
    }

    document.entries[0].size = 0
    document.entries.push({name: "good", sha256: crypto.hex(crypto.sha256(""))})
    switch result_value_4 in decode_catalog(json.encode(document)) {
    case fail:
        duplicate := result_value_4

    case ok:
        assert(false)
    }

    document.version = 2
    switch result_value_5 in decode_catalog(json.encode(document)) {
    case fail:
        unsupported := result_value_5

    case ok:
        assert(false)
    }

    switch result_value_6 in decode_catalog("not json") {
    case fail:
        malformed := result_value_6

    case ok:
        assert(false)
    }

    return ok
}

file fun wipe_test_folder(path: &string) {
    if os.is_dir(path) {
        children := os.list_dir(path) or {}
        for child in &children {
            wipe_test_folder("{path}/{child}")
        }
    }
    _ = os.remove(path)
}

@test fun asset_authoring_is_binary_atomic_and_scoped() -> void or string {
    when build.os == "web" || build.os == "android" || build.os == "ios" {
        switch result_status2 in write("x", "data") {
        case fail:

        case ok:
            assert(false)
        }

        return ok
    }
    else {
        folder := ".build/assets-api-{time.now()}"
        defer wipe_test_folder(&folder)
        data := "\0\xff\x80\0binary"
        write("глава/a b.bin", data, &folder)?
        actual := read("{folder}/глава/a b.bin", data.len)?
        assert(actual == data)
        switch result_value_7 in read("{folder}/глава/a b.bin", data.len - 1) {
        case fail:
            too_large := result_value_7

        case ok:
            assert(false)
        }

        write("глава/a b.bin", "replaced", &folder)?
        replaced := read("{folder}/глава/a b.bin")?
        assert(replaced == "replaced")
        write("empty", "", &folder, 0)?
        empty := read("{folder}/empty", 0)?
        assert(empty == "")
        document: Document = {format: "kontur-assets-v1", version: 1, entries: {{name: "{folder}/глава/a b.bin", size: 8, sha256: crypto.hex(crypto.sha256("replaced"))}}}
        write("catalog.json", json.encode(document), &folder)?
        catalog := load_catalog("{folder}/catalog.json")?
        checked := read_verified(&catalog, "{folder}/глава/a b.bin", 8)?
        assert(checked == "replaced")
        switch result_value_8 in read_verified(&catalog, "{folder}/глава/a b.bin", 7) {
        case fail:
            limit_failure := result_value_8

        case ok:
            assert(false)
        }

        switch result_status3 in write("../escape", "bad", &folder) {
        case fail:

        case ok:
            assert(false)
        }

        switch result_status4 in write("/escape", "bad", &folder) {
        case fail:

        case ok:
            assert(false)
        }

        switch result_status5 in write("x", "too large", &folder, 1) {
        case fail:

        case ok:
            assert(false)
        }

        // A failed replacement leaves the old value intact.
        switch result_status6 in write("глава/a b.bin", "invalid", &folder, 0) {
        case fail:

        case ok:
            assert(false)
        }

        preserved := read("{folder}/глава/a b.bin")?
        assert(preserved == "replaced")
        write("глава/a b.bin", "changed!", &folder)?
        switch result_value_9 in read_verified(&catalog, "{folder}/глава/a b.bin") {
        case fail:
            changed := result_value_9

        case ok:
            assert(false)
        }

        leftovers := os.list_dir("{folder}/глава")?
        assert(leftovers.len == 1 && leftovers[0] == "a b.bin")
        switch result_value_10 in read("{folder}/missing") {
        case fail:
            missing := result_value_10

        case ok:
            assert(false)
        }

        return ok
    }

    return ok
}
