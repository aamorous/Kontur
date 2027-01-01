package builder

import "std:crypto"
import "std:os"
import "std:strings"
import fault "tests/cache_limits.h"

@test fun atomic_cache_write_preserves_previous_bytes_on_a_real_partial_write() -> void or string {
    when build.os == "windows" {
        return ok
    }
    discover_root()?
    folder := "{root}/.build/cache-write-fault-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    path := "{folder}/record"
    write(&path, "previous")?
    data := strings.repeat("x", 4096)
    {
        unsafe {
            assert(fault.kt_cache_fault_start(64) == 0)
        }
        defer {
            unsafe {
                fault.kt_cache_fault_restore()
            }
        }
        switch reason in atomic_write(&path, &data) {
        case ok:
            panic("accepted a partial cache write")
        case fail:
            assert(reason.len > 0)
        }
    }
    assert((read(&path)?) == "previous")
    assert(kind("{path}.{pid()}.next") == 0)
    return ok
}

@test fun verified_download_repairs_truncation_and_preserves_old_bytes_on_rejection() -> void or string {
    discover_root()?
    folder := "{root}/.build/cache-download-{pid()}"
    mkdir(&folder)?
    defer {
        _ = remove_tree(&folder)
    }
    body := strings.repeat("trusted archive\n", 100)
    source := "{folder}/source.bin"
    archive := "{folder}/cached.bin"
    write(&source, &body)?
    write(&archive, "partial")?
    checksum := crypto.hex(crypto.sha256(&body))
    verified_download(&archive, "file://{source}", &checksum)?
    assert((read(&archive)?) == body)
    remove(&source)?
    // A valid cache is reusable with an unavailable origin.
    verified_download(&archive, "file://{source}", &checksum)?
    write(&source, "wrong server response")?
    switch reason in verified_download(&archive, "file://{source}", crypto.hex(crypto.sha256("new version"))) {
    case ok:
        panic("accepted a wrong archive checksum")
    case fail:
        assert(strings.contains(&reason, "checksum"))
    }
    assert((read(&archive)?) == body)
    assert(kind("{archive}.download-{pid()}") == 0)
    return ok
}

@test fun tls_source_tree_detects_same_size_corruption_and_repairs_partial_extraction() -> void or string {
    discover_root()?
    folder := "{root}/.build/cache-tls-{pid()}"
    defer {
        _ = remove_tree(&folder)
    }
    source := "{folder}/input/mbedtls-{TLS_VERSION}"
    mkdir("{source}/include/mbedtls")?
    mkdir("{source}/library")?
    write("{source}/include/mbedtls/ssl.h", "header")?
    write("{source}/include/mbedtls/extra.h", "extra")?
    write("{source}/library/ssl_tls.c", "source")?
    write("{source}/LICENSE", "license")?
    archive := "{folder}/source.tar.bz2"
    command: list[string] = {"tar", "-cjf", archive.clone(), "-C", "{folder}/input", "mbedtls-{TLS_VERSION}"}
    run(*command)?
    target := "{folder}/cache"
    mkdir("{target}/include/mbedtls")?
    write("{target}/include/mbedtls/ssl.h", "cut")?
    write("{target}/kontur-source.sha256", TLS_SOURCE_SHA256)?
    _ = tls_unpack_source(&archive, &target)?
    assert(tls_source_valid(&target))
    write("{target}/library/ssl_tls.c", "broken")?
    assert(!tls_source_valid(&target))
    _ = tls_unpack_source(&archive, &target)?
    assert(tls_source_valid(&target) && (read("{target}/library/ssl_tls.c")?) == "source")
    remove("{target}/include/mbedtls/extra.h")?
    assert(!tls_source_valid(&target))
    _ = tls_unpack_source(&archive, &target)?
    assert(tls_source_valid(&target))
    return ok
}
