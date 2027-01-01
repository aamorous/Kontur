package builder

import "std:json"
import "std:os"
import "std:strings"

struct XzPackage {
    format, platform, arch, executable, sha256: string
    bytes: int
}

fun xz_binary() -> string or string {
    explicit := env("KONTUR_XZ")
    if explicit != "" {
        path := absolute(&explicit)
        if kind(&path) != 1 || os.path_base(&path) != "xz{suffix()}" {
            return fail "KONTUR_XZ: expected an executable named xz{suffix()}: {path}"
        }
        return ok path
    }
    platform := host_os()
    arch := host_arch()
    base := engine_file("tools/xz/prebuilt")
    manifest := "{base}/{platform}-{arch}.json"
    if kind(&manifest) != 1 {
        installed := which("xz")
        if installed != "" {
            return ok installed
        }
        return fail "xz prebuilt is unavailable for {platform}/{arch}; install xz or set KONTUR_XZ"
    }
    info: XzPackage
    data := read(&manifest)?
    json.decode(data, *info)?
    expected := "{platform}-{arch}/xz{suffix()}"
    if info.format != "kontur-xz-v1" || info.platform != platform || info.arch != arch || info.executable != expected || info.bytes < 1 || info.bytes > 16 * 1024 * 1024 || info.sha256.len != 64 {
        return fail "invalid xz prebuilt manifest: {manifest}"
    }
    binary := "{base}/{expected}"
    if kind(&binary) != 1 || is_link(&binary) || file_size(&binary) != info.bytes {
        return fail "xz prebuilt size/type mismatch: {binary}"
    }
    actual := digest(&binary)?
    if actual != info.sha256 {
        return fail "xz prebuilt checksum mismatch: {binary}"
    }
    return ok binary
}

fun setup_archive_tools() -> void or string {
    binary := xz_binary()?
    folder := os.path_dir(&binary)
    separator := host_os() == "windows" ? ";" : ":"
    current := env("PATH")
    if current == folder || strings.starts(&current, "{folder}{separator}") {
        return ok
    }
    return set_env("PATH", "{folder}{separator}{current}")
}
