package builder

import "std:crypto"

// NativeActivity resolves libmain.so before calling into the application.
// Install a small entry library and load the packed module through the same
// class loader, including secondary processes using JNI.
fun android_runtime(library, out: &string, sdk: int, enabled: bool) -> string or string {
    hash := enabled ? crypto.hex(crypto.sha256(read(library)?)) : ""
    write("{out}/MainDigest.java", "package engine; final class MainDigest {{ static final String VALUE = \"{hash}\"; }}\n")?
    if !enabled {
        return ok library.clone()
    }
    ndk := env("ANDROID_NDK_HOME", env("ANDROID_NDK_ROOT"))
    clang := latest("{ndk}/toolchains/llvm/prebuilt", "bin/clang{suffix()}")?
    target := options.android_arch == "arm64" ? "aarch64" : "x86_64"
    decoder := "{out}/decoder.c"
    extract: list[string] = {options.compiler.clone(), "self", "file", "vendor/xz/decoder.c"}
    _ = capture(*extract, &decoder)?
    loader := "{out}/bootstrap.so"
    flags: list[string] = {clang, "--target={target}-linux-android{sdk}", "-Oz", "-fPIC", "-fvisibility=hidden", "-DKE_PACKED_BOOTSTRAP", engine_file("platform/android/packed_main.c"), engine_file("src/internal/platform/libpack.c"), decoder}
    analysis := flags.clone()
    append_more(*analysis, {"--analyze", "-Xanalyzer", "-analyzer-output=text", "-Werror"})
    run(*analysis)?
    append_more(*flags, {"-shared", "-Wl,-z,defs,-z,noexecstack,-z,max-page-size=16384,-s", "-landroid", "-ldl", "-o", loader.clone()})
    run(*flags)?
    return ok loader
}
