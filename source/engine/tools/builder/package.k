package builder

import "std:strings"
import "std:os"
import "std:json"
import "std:zip"
import "std:fmt"

struct BuildPackage {
    format, platform, arch, archive, sha256, executable, executable_sha256, language: string
    bytes, executable_bytes, tool_version: int
    sources: map[string, string]
}

fun package_builder() -> void or string {
    platform := host_os()
    arch := host_arch()
    name := "build{suffix()}"
    out := options.out == "" ? engine_file("tools/builder/prebuilt") : options.out.clone()
    mkdir(&out)?
    folder := "{build_dir()}/package-builder-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    copy(executable, "{folder}/{name}")?
    chmod("{folder}/{name}")?
    notices := "{folder}/build-licenses"
    mkdir(&notices)?
    source := read(engine_file("vendor/stb/stb_truetype.h"))?
    lines := strings.split(&source, "\n")
    notice: string
    found := false
    for line in &lines {
        if strings.starts(line, "This software is available under 2 licenses") {
            found = true
            notice = ""
        }
        if found {
            notice.push(line)
            notice.push("\n")
        }
    }
    if !found {
        return fail "missing stb license"
    }
    write("{notices}/stb-LICENSE.txt", &notice)?
    write("{notices}/README.txt", "The builder is compiled from Kontur sources in tools/builder.\nIt includes the Kontur standard library and stb font/image routines.\nNo Python interpreter, Python standard library or PyInstaller is included.\n")?
    archive := "{platform}-{arch}.tar.xz"
    if platform == "windows" {
        archive = "{platform}-{arch}.zip"
        files: list[zip.File]
        zip_add(*files, "{folder}/{name}", &name)?
        zip_add(*files, "{notices}/stb-LICENSE.txt", "build-licenses/stb-LICENSE.txt")?
        zip_add(*files, "{notices}/README.txt", "build-licenses/README.txt")?
        write("{out}/{archive}", zip.write(&files))?
    } else {
        tar: list[string] = {"tar", "-cf", "{folder}/bundle.tar", "-C", (folder).clone(), (name).clone(), "build-licenses"}
        run(*tar)?
        compressor := xz_binary()?
        xz: list[string] = {compressor, "-9e", "--threads=1", "--force", "{folder}/bundle.tar"}
        run(*xz)?
        copy("{folder}/bundle.tar.xz", "{out}/{archive}")?
    }
    archive_hash := digest("{out}/{archive}")?
    executable_hash := digest(executable)?
    record: BuildPackage = {format: "kontur-build-v2", platform: (platform).clone(), arch: (arch).clone(), archive: (archive).clone(), sha256: archive_hash, executable: name,
        executable_sha256: executable_hash, executable_bytes: file_size(executable), bytes: file_size("{out}/{archive}"), language: "Kontur", tool_version: TOOL_VERSION}
    files: list[string]
    walk(engine_file("tools/builder"), *files)?
    for path in &files {
        ext := os.path_ext(path)
        if ext == ".k" || ext == ".c" || ext == ".h" || ext == ".java" {
            sdk_root := engine_dir()
            record.sources[path[sdk_root.len + 1..path.len]] = digest(path)?
        }
    }
    record.sources["lang/kontur.c"] = digest("{language_dir()}/kontur.c")?
    for path in &list[string] {
        "src/ui/font/native.c", "src/ui/font/native.h", "vendor/stb/stb_truetype.h", "vendor/stb/stb_image.h", "vendor/stb/stb_image_write.h"
    } {record.sources[path] = digest(engine_file(path))?}
    write("{out}/{platform}-{arch}.json", json.encode(record))?
    fmt.println("{out}/{archive}: {record.bytes} bytes; executable: {record.executable_bytes} bytes")
    return ok
}
