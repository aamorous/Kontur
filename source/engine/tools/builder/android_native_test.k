package builder

import "std:strings"
import "std:zip"
import "std:temp"
import native "./host/native.h"

file fun native_elf_fixture(machine: u64 = 183, alignment: u64 = 16384, elf_type: u64 = 3, offset: u64 = 64, entry: u64 = 0) -> string {
    out: string = "\x7fELF\x02\x01\x01"
    out.push(strings.repeat("\0", 9))
    put_le(*out, elf_type, 2)
    put_le(*out, machine, 2)
    put_le(*out, 1, 4)
    put_le(*out, entry, 8)
    put_le(*out, offset, 8)
    put_le(*out, 0, 8)
    put_le(*out, 0, 4)
    put_le(*out, 64, 2)
    put_le(*out, 56, 2)
    put_le(*out, 1, 2)
    put_le(*out, 0, 2)
    put_le(*out, 0, 2)
    put_le(*out, 0, 2)
    put_le(*out, 1, 4)
    put_le(*out, 5, 4)
    put_le(*out, 0, 8)
    put_le(*out, 0, 8)
    put_le(*out, 0, 8)
    put_le(*out, 120, 8)
    put_le(*out, 120, 8)
    put_le(*out, alignment, 8)
    return out
}

file fun native_pie_fixture(interpreter: &string, elf_type: u64 = 3) -> string {
    base := native_elf_fixture(elf_type: elf_type, entry: 64)
    out := base[0..56].clone()
    put_le(*out, 2, 2)
    out.push(base[58..64])
    bytes := u64(176 + interpreter.len + 1)
    put_le(*out, 1, 4)
    put_le(*out, 5, 4)
    put_le(*out, 0, 8)
    put_le(*out, 0, 8)
    put_le(*out, 0, 8)
    put_le(*out, bytes, 8)
    put_le(*out, bytes, 8)
    put_le(*out, 16384, 8)
    put_le(*out, 3, 4)
    put_le(*out, 4, 4)
    put_le(*out, 176, 8)
    put_le(*out, 176, 8)
    put_le(*out, 176, 8)
    put_le(*out, u64(interpreter.len + 1), 8)
    put_le(*out, u64(interpreter.len + 1), 8)
    put_le(*out, 1, 8)
    out.push(interpreter)
    out.push(u8(0))
    return out
}

@test fun android_native_manifest_paths_are_optional_and_validate_placeholders() -> void or string {
    discover_root()?
    original := read(engine_file("tools/builder/testdata/game.manifest"))?
    plain := manifest_parse(&original)?
    assert(plain.android.native_files.len == 0)
    relative := "kapp/plugin/prebuilt/{{abi}}/libplugin.so"
    data := manifest_parse(strings.replace(&original, "[android]", "[android]\nnative_files=['{relative}']"))?
    assert(data.android.native_files.len == 1)
    assert((android_native_relative(relative, "arm64")?) == "kapp/plugin/prebuilt/arm64-v8a/libplugin.so")
    assert((android_native_relative("native/{{arch}}/libextension.so", "x64")?) == "native/x64/libextension.so")
    for invalid in &list[string] {
        "native_files='bad'", "native_files=[1]", "native_files=['']",
        "native_files=['/tmp/libnative.so']", "native_files=['../libnative.so']",
        "native_files=['C:/libnative.so']", "native_files=['native/../libnative.so']",
        "native_files=['native//libnative.so']", "native_files=['native/*/libnative.so']",
        "native_files=['native/{{unknown}}/libnative.so']", "native_files=['native/plugin']",
        "native_files=['native/libmain.so']", "native_files=['native/libkontur_tls.so']",
        "native_files=['native/libnative.so','native/libnative.so']"
    } {
        switch manifest_parse(strings.replace(&original, "[android]", "[android]\n{invalid}")) {
        case fail:
        case ok:
            panic("accepted invalid native_files: {invalid}")
        }
    }
    return ok
}

@test fun android_native_elf_accepts_shared_pie_and_static_and_checks_abi_alignment_bounds() -> void or string {
    library := native_elf_fixture()
    pie := native_elf_fixture(entry: 64)
    x64 := native_elf_fixture(machine: 62)
    android_validate_native_elf(&library, "arm64")?
    android_validate_native_elf(&pie, "arm64")?
    android_validate_native_elf(&x64, "x64")?
    android_validate_native_elf(native_pie_fixture("/system/bin/linker64"), "arm64")?
    android_validate_native_elf(native_elf_fixture(elf_type: 2, entry: 64), "arm64")?
    for invalid in &list[string] {
        "not ELF", library[0..63].clone(), library[0..119].clone(),
        native_elf_fixture(machine: 62), native_elf_fixture(elf_type: 2),
        native_elf_fixture(elf_type: 2, entry: 120), native_pie_fixture("/system/bin/linker64", elf_type: 2),
        native_elf_fixture(alignment: 4096), native_elf_fixture(alignment: 24576),
        native_elf_fixture(offset: 0xffffffffffffffff), native_pie_fixture("/lib/ld-linux-aarch64.so.1")
    } {
        switch android_validate_native_elf(invalid, "arm64") {
        case fail:
        case ok:
            panic("accepted incompatible/malformed native ELF")
        }
    }
    return ok
}

@test fun android_native_loads_project_files_and_rejects_package_collisions() -> void or string {
    discover_root()?
    relative := ".build/native-test-{pid()}"
    folder := "{root}/{relative}"
    mkdir("{folder}/arm64-v8a")?
    mkdir("{folder}/second")?
    defer {
        _ = remove_tree(&folder)
    }
    write("{folder}/arm64-v8a/libprobe.so", native_elf_fixture(entry: 64))?
    data: Android = {native_files: {"{relative}/{{abi}}/libprobe.so"}}
    extras := android_load_native_files(*data, "arm64")?
    assert(extras.len == 1 && extras[0].name == "lib/arm64-v8a/libprobe.so")
    files: list[zip.File] = {{name: "classes.dex", data: "dex"}}
    android_append_native_files(*files, *extras)?
    assert(files.len == 2 && files[1].data == native_elf_fixture(entry: 64))
    switch android_append_native_files(*files, *extras) {
    case fail:
        assert(files.len == 2)
    case ok:
        panic("overwrote an existing SDK native payload")
    }
    write("{folder}/second/libprobe.so", native_elf_fixture())?
    data.native_files.push("{relative}/second/libprobe.so")
    switch android_load_native_files(*data, "arm64") {
    case fail:
    case ok:
        panic("accepted duplicate output filenames")
    }
    data.native_files = {"{relative}/{{abi}}/libprobe.so"}
    switch android_load_native_files(*data, "x64") {
    case fail:
    case ok:
        panic("accepted missing target ABI")
    }
    when build.os != "windows" {
        outside := "{root}-native-outside-{pid()}"
        mkdir(&outside)?
        defer {
            _ = remove_tree(&outside)
        }
        write("{outside}/liboutside.so", native_elf_fixture())?
        unsafe {
            if native.kb_link(temp.cstr("{outside}/liboutside.so"), temp.cstr("{folder}/arm64-v8a/liboutside.so")) != 0 {
                return fail "could not create native source symlink fixture"
            }
        }
        data.native_files = {"{relative}/{{abi}}/liboutside.so"}
        switch android_load_native_files(*data, "arm64") {
        case fail:
        case ok:
            panic("accepted a symlink outside the project")
        }
    }
    return ok
}
