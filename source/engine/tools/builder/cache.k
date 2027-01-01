package builder

import "std:os"
import "std:temp"
import native "host/native.h"

struct CacheLease {
    handle: int
}

@drop fun release_cache_lease(lease: CacheLease) {
    unsafe {
        native.kb_unlock(i64(lease.handle))
    }
}

fun cache_lock(path: &string) -> CacheLease or string {
    mkdir(os.path_dir(path))?
    handle: i64 = -1
    unsafe {
        handle = native.kb_lock(temp.cstr(path))
    }
    if handle < 0 {
        return fail native_error(path)
    }
    return ok {handle: int(handle)}
}

// A failed download never replaces an existing entry. A corrupt old entry is
// retried automatically instead of requiring the caller to delete its cache.
fun verified_download(archive, url, checksum: &string) -> void or string {
    lease := cache_lock("{archive}.lock")?
    if kind(archive) == 1 && (digest(archive) or "") == checksum {
        return ok
    }
    pending := "{archive}.download-{pid()}"
    defer {
        _ = remove(&pending)
    }
    command: list[string] = {"curl", "--fail", "--location", "--retry", "3", "--silent", "--show-error", "--output", pending.clone(), url.clone()}
    run(*command)?
    actual := digest(&pending)?
    if actual != checksum {
        return fail "download checksum mismatch: {archive}"
    }
    return rename(&pending, archive)
}
