package builder

import "std:strings"
import "std:os"
import "std:fmt"
import native "./host/native.h"

struct Options {
    target, compiler, out, manifest, renderer, renderer_chain, arch, cc, jobs, sign, name: string
    android_sdk, build_tools, android_jar, android_arch, source, output, cache, assets_root: string
    defines, watch_roots, arguments, native_options: list[string]
    dev, size: bool
    debug, asan, check, watch, package_only, android_bundle, metal_source, d3d12_dxbc, module, reuse, run, executable_only, renderer_explicit, hot, hot_module, update_sdk_lock, incremental, cache_info, no_cache: bool
}

options: Options
const TOOL_VERSION = 16

fun host_os() -> string {
    unsafe {
        return string(native.kb_host_os()).clone()
    }
}

fun host_arch() -> string {
    unsafe {
        return string(native.kb_host_arch()).clone()
    }
}

fun suffix() -> string {
    return host_os() == "windows" ? ".exe" : ""
}

fun project_arch(value: &string) -> string {
    switch value {
    case "amd64", "x86_64", "x86-64":
        return "x64"
    case "aarch64":
        return "arm64"
    case "wasm":
        return "wasm32"
    }
    return value.clone()
}

fun usage() {
    fmt.println("Kontur native build — no Python runtime\nusage: build [linux|web|android|aab|windows|macos|ios] [options]\n       build watch [SOURCE] [options] Linux: automatic engine hot reload\n       build manifest [--check]       validate/generate game_manifest.k\n       build aab [--manifest FILE]    build a signed Android App Bundle\n       build android-manifest        inspect generated Android XML and overlay\n       build check-scripts           type-check app scripts without starting it\n       build assets                   prepare SDF fonts and UI\n       build shaders                  install cached shader tools\n       build xz                       print the verified bundled xz path\n       build atlas                    bake configured image atlases\n       build tls                      build pinned Android TLS provider\n       build server [--watch]         build/run configured backend\n       build server-build|server-restart|migrate\n       build setup go | command NAME\n       build check                    run language, engine and app tests\n       build watch-source SOURCE --output FILE [--module|--run --reuse]\n\n--compiler PATH  --out DIR       --manifest PATH  --renderer NAME\n--update-sdk-lock               approve and write selected store SDK lock\n--cc COMMAND     --jobs auto|N   --arch x64|arm64  --debug --asan --check\n--backend c  --verify-ir --audit-native --size\n--incremental   --cache-info    --no-cache\n--package-only   --android-arch arm64|x64 --android-sdk DIR\n--build-tools DIR --android-jar FILE --sign IDENTITY --metal-source --d3d12-dxbc")
}

fun parse_options(args: *list[string]) -> void or string {
    options = {target: host_os(), compiler: default_compiler(), manifest: default_manifest(), jobs: "auto", android_arch: "arm64",
        android_sdk: android_sdk_root(), build_tools: env("ANDROID_BUILD_TOOLS"), android_jar: env("ANDROID_JAR")}
    i := 1
    if i < args.len && !strings.starts(args[i], "-") {
        options.target = (args[i]).clone()
        i += 1
    }
    if options.target == "watch" {
        options.target = "linux"
        options.watch = true
        if i < args.len && !strings.starts(args[i], "-") {
            options.source = absolute(args[i])
            i += 1
        }
    }
    if options.target == "watch-source" || options.target == "watch-build" || options.target == "pack-library" {
        if i >= args.len {
            return fail "watch-source needs a source file/directory"
        }
        options.source = absolute(args[i])
        i += 1
    }
    if options.target == "setup" || options.target == "command" {
        if i >= args.len || strings.starts(args[i], "-") {
            return fail "{options.target} needs a name"
        }
        options.name = (args[i]).clone()
        i += 1
    }
    for i < args.len {
        flag := (args[i]).clone()
        i += 1
        if flag == "--help" || flag == "-h" {
            usage()
            os.exit(0)
        }
        if flag == "--version" {
            fmt.println("Kontur native builder {TOOL_VERSION}")
            os.exit(0)
        }
        if flag == "--update-sdk-lock" {
            options.update_sdk_lock = true
            continue
        }
        if flag == "--incremental" {
            options.incremental = true
            continue
        }
        if flag == "--cache-info" {
            options.cache_info = true
            continue
        }
        if flag == "--no-cache" {
            options.no_cache = true
            continue
        }
        if flag == "--verify-ir" || flag == "--audit-native" || flag == "--keep-ir" || flag == "--no-lto" {
            options.native_options.push(flag)
            continue
        }
        if flag == "--size" {
            options.size = true
            continue
        }
        if flag == "--debug" {
            options.debug = true
            continue
        }
        if flag == "--asan" {
            options.asan = true
            continue
        }
        if flag == "--check" {
            options.check = true
            continue
        }
        if flag == "--watch" && options.target != "watch-source" {
            options.watch = true
            continue
        }
        if flag == "--package-only" {
            options.package_only = true
            continue
        }
        if flag == "--metal-source" {
            options.metal_source = true
            continue
        }
        if flag == "--d3d12-dxbc" {
            options.d3d12_dxbc = true
            continue
        }
        if flag == "--module" {
            options.module = true
            continue
        }
        if flag == "--hot" {
            options.hot = true
            continue
        }
        if flag == "--hot-module" {
            options.hot = true
            options.hot_module = true
            continue
        }
        if flag == "--run" {
            options.run = true
            continue
        }
        if flag == "--reuse" {
            options.reuse = true
            continue
        }
        if flag == "--executable" {
            options.executable_only = true
            continue
        }
        if strings.starts(&flag, "-D") && flag != "-D" {
            options.defines.push((flag[2..flag.len]).clone())
            continue
        }
        if i >= args.len {
            return fail "missing value after {flag}"
        }
        value := (args[i]).clone()
        i += 1
        switch flag {
        case "--compiler":
            options.compiler = absolute(&value)
        case "--out":
            options.out = absolute(&value)
        case "--manifest":
            options.manifest = absolute(&value)
        case "--renderer":
            options.renderer = value
            options.renderer_explicit = true
        case "--backend":
            if value != "c" {
                return fail "direct MIR to LLVM is disabled. Use --backend c or omit --backend."
            }
            options.native_options.push("--backend")
            options.native_options.push(value)
        case "--arch":
            options.arch = project_arch(&value)
        case "--cc":
            options.cc = value
        case "--jobs":
            options.jobs = value
        case "--sign":
            options.sign = value
        case "--android-sdk":
            options.android_sdk = absolute(&value)
        case "--build-tools":
            options.build_tools = absolute(&value)
        case "--android-jar":
            options.android_jar = absolute(&value)
        case "--android-arch":
            options.android_arch = project_arch(&value)
        case "--output":
            options.output = absolute(&value)
        case "--cache":
            options.cache = absolute(&value)
        case "--assets-root":
            options.assets_root = absolute(&value)
        case "--watch":
            options.watch_roots.push(absolute(&value))
        case "--arg":
            options.arguments.push(value)
        case "-D":
            options.defines.push(value)
        case:
            return fail "unknown option {flag}"
        }
    }
    if options.target == "web" && options.arch == "wasm32" {
        options.arch = ""
    } else if options.target == "web" && options.arch != "" {
        return fail "web requires wasm32"
    }
    if options.arch != "" && options.arch != "x64" && options.arch != "arm64" {
        return fail "--arch: x64 or arm64"
    }
    if options.android_arch != "x64" && options.android_arch != "arm64" {
        return fail "--android-arch: x64 or arm64"
    }
    if options.target == "aab" {
        options.target = "android"
        options.android_bundle = true
        if options.out == "" {
            options.out = "{build_dir()}/qet-android-aab"
        }
    }
    if options.android_bundle && options.run {
        return fail "AAB cannot be installed directly; build android for an APK or use bundletool build-apks"
    }
    for entry in &options.defines {
        name := strings.split(entry, "=")[0].clone()
        if renderer_reserved(&name) {
            return fail "reserved build flag {name}; use --renderer or [renderers]"
        }
    }
    _ = jobs(options.jobs)?
    return set_env("KONTUR_JOBS", options.jobs)
}
