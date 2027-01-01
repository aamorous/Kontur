// Android TLS delivery. The runtime loads a dedicated transport, never Android's
// private libssl. These sources contain no Python/Gradle/CMake build dependency.
package builder

import "std:os"
import "std:process"
import "std:strings"
import "std:crypto"
import "std:json"
import "std:time"

const TLS_VERSION = "3.6.7"
const TLS_SOURCE_SHA256 = "a7e8bcbec0e6f761b4af24f25677626b35f762f68eef79c08677a363212d11f6"

struct TlsRecord {
    format, source, profile, key, sha256: string
    bytes: int
}

struct TlsJob {
    child: process.Handle
    log: string
}

fun tls_source_tree(folder: &string) -> string or string {
    files: list[string]
    walk("{folder}/include", *files)?
    walk("{folder}/library", *files)?
    files.push("{folder}/LICENSE")
    sort_strings(*files)
    identity := TLS_SOURCE_SHA256.clone()
    for path in &files {
        hash := digest(path)?
        identity.push("\n{path[folder.len..]}:{hash}")
    }
    return ok crypto.hex(crypto.sha256(&identity))
}

fun tls_source_valid(folder: &string) -> bool {
    if kind("{folder}/include/mbedtls/ssl.h") != 1 || kind("{folder}/library/ssl_tls.c") != 1 {
        return false
    }
    tree := tls_source_tree(folder) or return false
    return (read("{folder}/kontur-source.sha256") or "") == "{TLS_SOURCE_SHA256}\n{tree}"
}

file fun tls_source() -> string or string {
    folder := "{cache_home()}/tls/mbedtls-{TLS_VERSION}"
    archive := "{cache_home()}/tls/mbedtls-{TLS_VERSION}.tar.bz2"
    lease := cache_lock("{folder}.lock")?
    if tls_source_valid(&folder) {
        return ok folder
    }
    verified_download(&archive,
        "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-{TLS_VERSION}/mbedtls-{TLS_VERSION}.tar.bz2",
        TLS_SOURCE_SHA256)?
    return tls_unpack_source(&archive, &folder)
}

// Publishing a complete source tree also repairs a prior interrupted extraction.
fun tls_unpack_source(archive, folder: &string) -> string or string {
    lease := cache_lock("{folder}.unpack.lock")?
    if tls_source_valid(folder) {
        return ok folder.clone()
    }
    stage := "{folder}.unpack-{pid()}"
    if kind(&stage) != 0 {
        remove_tree(&stage)?
    }
    mkdir(&stage)?
    defer {
        _ = remove_tree(&stage)
    }
    command: list[string] = {"tar", "-xjf", archive.clone(), "-C", (stage).clone(), "--strip-components=1",
        "mbedtls-{TLS_VERSION}/include", "mbedtls-{TLS_VERSION}/library", "mbedtls-{TLS_VERSION}/LICENSE"}
    run(*command)?
    tree := tls_source_tree(&stage)?
    write("{stage}/kontur-source.sha256", "{TLS_SOURCE_SHA256}\n{tree}")?
    if kind(folder) != 0 {
        remove_tree(folder)?
    }
    rename(&stage, folder)?
    return ok folder.clone()
}

file fun tls_stop(jobs: *list[TlsJob]) {
    for job in &jobs {
        if poll(job.child) == -1 {
            _ = signal(job.child)
            _ = wait(job.child)
        }
        forget(job.child)
    }
}

file fun tls_collect(jobs: *list[TlsJob]) -> void or string {
    for i in 0..jobs.len {
        if poll(jobs[i].child) == -1 {
            continue
        }
        job := jobs[i].take()
        status := poll(job.child)
        forget(job.child)
        jobs.remove(i)
        if status != 0 {
            message := read(job.log) or ""
            return fail "MbedTLS compilation failed ({status}): {message}"
        }
        return ok
    }
    return ok
}

// Returns the shared library to zip into lib/<abi>/; the notice is copied beside
// the app. Both source and output caches are checked, and vendor C respects the
// same --jobs budget and Android optimization profile as the app. Standalone
// callers default to speed; size and speed outputs never share a cache entry.
fun tls_android(arch: &string, min_sdk: int, out: &string, profile: &string = "speed") -> string or string {
    if (arch != "arm64" && arch != "x64") || min_sdk < 21 || min_sdk > 100 {
        return fail "TLS: Android arm64/x64 and API >= 21 required"
    }
    if profile != "speed" && profile != "size" {
        return fail "TLS: expected speed or size optimization profile"
    }
    optimize := profile == "size" ? "-Oz" : "-O3"
    ndk := env("ANDROID_NDK_HOME", env("ANDROID_NDK_ROOT"))
    if ndk == "" {
        return fail "TLS: set ANDROID_NDK_HOME"
    }
    triple := arch == "arm64" ? "aarch64-linux-android" : "x86_64-linux-android"
    // Windows NDK compiler drivers are .cmd; invoking clang directly is portable
    // and lets it find the sysroot relative to its installation.
    compiler := latest("{ndk}/toolchains/llvm/prebuilt", "bin/clang{suffix()}")?
    strip := latest("{ndk}/toolchains/llvm/prebuilt", "bin/llvm-strip{suffix()}")?
    source := tls_source()?
    adapter := engine_file("src/network/tls")
    identity := "kontur-tls-provider-v2:{profile}:{optimize}:{arch}:{min_sdk}:{compiler}:{TLS_SOURCE_SHA256}"
    identity.push(read("{ndk}/source.properties")?)
    identity.push(digest(engine_file("tools/builder/tls.k"))?)
    identity.push(digest(&compiler)?)
    for variable in &list[string] {
        "CPATH", "C_INCLUDE_PATH", "LIBRARY_PATH"
    } {identity.push(env(variable))}
    sources: list[string]
    walk("{source}/library", *sources)?
    headers: list[string]
    walk("{source}/include", *headers)?
    for path in &headers {
        identity.push(digest(path)?)
    }
    for path in &sources {
        identity.push(digest(path)?)
    }
    for name in &list[string] {
        "provider.h", "kontur_mbedtls_config.h", "mbedtls.c"
    } {identity.push(digest("{adapter}/{name}")?)}
    key := crypto.hex(crypto.sha256(&identity))
    folder := "{cache_home()}/tls/android-{arch}-{key}"
    binary := "{folder}/libkontur_tls.so"
    record_path := "{folder}/record.json"
    valid := false
    if kind(&record_path) == 1 && kind(&binary) == 1 {
        record: TlsRecord
        text := read(&record_path)?
        switch result_status in json.decode(text, *record) {
        case fail:

        case ok:

            actual := digest(&binary)?
            valid = record.format == "kontur-tls-v2" && record.source == TLS_SOURCE_SHA256 && record.profile == profile && record.key == key && record.bytes == file_size(&binary) && record.sha256 == actual
        }
    }
    if !valid {
        stage := "{folder}.build-{pid()}"
        mkdir(&stage)?
        defer {
            _ = remove_tree(&stage)
        }
        limit := jobs(options.jobs)?
        active: list[TlsJob]
        defer tls_stop(*active)
        objects: list[string]
        sources.push("{adapter}/mbedtls.c")
        for index in 0..sources.len {
            path := (sources[index]).clone()
            if !strings.ends(&path, ".c") {
                continue
            }
            for active.len >= limit {
                tls_collect(*active)?
                if active.len >= limit {
                    time.sleep(0.01)
                }
            }
            object := "{stage}/{index}.o"
            log := "{stage}/{index}.log"
            command: list[string] = {compiler.clone(), "--target={triple}{min_sdk}", "-std=c99", optimize.clone(), "-DNDEBUG", "-fPIC", "-fvisibility=hidden", "-ffunction-sections", "-fdata-sections", "-w",
                "-DMBEDTLS_CONFIG_FILE=\"kontur_mbedtls_config.h\"", "-I{adapter}", "-I{source}/include", "-c", path, "-o", (object).clone()}
            child := start(*command, &log)?
            active.push({child: child, log: log})
            objects.push(object)
        }
        for active.len > 0 {
            tls_collect(*active)?
            if active.len > 0 {
                time.sleep(0.01)
            }
        }
        pending := "{stage}/libkontur_tls.so"
        command: list[string] = {compiler, "--target={triple}{min_sdk}", "-shared", "-Wl,--gc-sections", "-Wl,-z,max-page-size=16384", "-Wl,-z,common-page-size=16384", "-Wl,-soname,libkontur_tls.so", "-o", (pending).clone()}
        append_flags(*command, *objects)
        command.push("-lm")
        run(*command)?
        strip_args: list[string] = {strip, "--strip-unneeded", (pending).clone()}
        run(*strip_args)?
        binary_hash := digest(&pending)?
        record: TlsRecord = {format: "kontur-tls-v2", source: (TLS_SOURCE_SHA256).clone(), profile: profile.clone(), key: key, sha256: binary_hash, bytes: file_size(&pending)}
        write("{stage}/record.json", json.encode(record))?
        mkdir(&folder)?
        // Files become visible only after successful compilation and hashing.
        copy(&pending, "{binary}.next-{pid()}")?
        rename("{binary}.next-{pid()}", &binary)?
        atomic_write(&record_path, json.encode(record))?
    }
    mkdir(out)?
    copy("{source}/LICENSE", "{out}/mbedtls-LICENSE.txt")?
    return ok binary
}
