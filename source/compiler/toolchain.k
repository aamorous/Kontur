// --cc and KONTUR_CC may contain a command or a target-specific alias.
// Discovered SDK paths are single arguments in the same command grammar.
@safe extern fun kc_cc_option() -> int

fun cc_explicit() -> int {
    option := kc_cc_option()
    if option != 0 {
        return option
    }
    value := kc_path_environment(tc_native_text("KONTUR_CC"))
    return kc_cv_text_size(value) != 0 ? value : 0
}

fun cc_quote_path(path: int) -> string {
    text := tr_text(path)
    for i in 0..text.len {
        if sh_space(text[i]) || text[i] == '"' || text[i] == '\'' {
            out := "\"".clone()
            for j in 0..text.len {
                if text[j] == '\\' || text[j] == '"' {
                    out.push(u8('\\'))
                }
                out.push(text[j])
            }
            out.push(u8('"'))
            return out
        }
    }
    return text
}

// Compare digit runs without parsing unbounded directory names as integers.
// For example, 27.10 must win over 27.9 regardless of enumeration order.
fun cc_newer(left, right: &string) -> bool {
    i, j: int
    for i < left.len && j < right.len {
        if digit(left[i]) && digit(right[j]) {
            a, b := i, j
            for i < left.len && digit(left[i]) {
                i += 1
            }
            for j < right.len && digit(right[j]) {
                j += 1
            }
            for a + 1 < i && left[a] == '0' {
                a += 1
            }
            for b + 1 < j && right[b] == '0' {
                b += 1
            }
            if i - a != j - b {
                return i - a > j - b
            }
            for a < i {
                if left[a] != right[b] {
                    return left[a] > right[b]
                }
                a += 1
                b += 1
            }
        } else {
            if left[i] != right[j] {
                return left[i] > right[j]
            }
            i += 1
            j += 1
        }
    }
    return i < left.len
}

fun cc_ndk_clang(ndk: int) -> int {
    host := tr_text(kc_cli_host(true))
    os := host == "macos" ? "darwin" : host
    base := package_child(ndk, "toolchains/llvm/prebuilt")
    for arch in & {"arm64", "x86_64"} {
        if arch == "arm64" && tr_text(kc_cli_host(false)) != "arm64" {
            continue
        }
        file := package_child(base, "{os}-{arch}/bin/clang")
        if kc_path_kind(file) == 1 {
            return file
        }
        exe := tc_native_text("{tr_text(file)}.exe")
        if kc_path_kind(exe) == 1 {
            return exe
        }
    }
    return 0
}

fun cc_sdk_clang(sdk: int) -> int {
    root := package_child(sdk, "ndk")
    folders := kc_directory(root)
    best := 0
    if folders != 0 {
        defer kc_directory_close(folders)
        version: string
        for i in 0..kc_directory_length(folders) {
            if kc_directory_entry(folders, i, true) == 0 {
                continue
            }
            name := kc_directory_entry(folders, i, false)
            value := tr_text(name)
            if value.len == 0 || !digit(value[0]) || !cc_newer(&value, &version) {
                continue
            }
            path := cc_ndk_clang(kc_path_join(root, name))
            if path != 0 {
                best = path
                version = value
            }
        }
    }
    if best != 0 {
        return best
    }
    return cc_ndk_clang(package_child(sdk, "ndk-bundle"))
}

fun cc_android_clang() -> int {
    for env in & {"ANDROID_NDK_HOME", "ANDROID_NDK_ROOT", "ANDROID_NDK"} {
        path := kc_path_environment(tc_native_text(env))
        if kc_cv_text_size(path) > 0 && kc_path_kind(path) == 2 {
            return cc_ndk_clang(path)
        }
    }
    for env in & {"ANDROID_HOME", "ANDROID_SDK_ROOT", "HOME", "LOCALAPPDATA"} {
        path := kc_path_environment(tc_native_text(env))
        if kc_cv_text_size(path) == 0 {
            continue
        }
        sdk := env == "HOME" || env == "LOCALAPPDATA" ? package_child(path, "Android/Sdk") : path
        if found := cc_sdk_clang(sdk); found != 0 {
            return found
        }
        if env == "HOME" {
            if found := cc_sdk_clang(package_child(path, "Library/Android/sdk")); found != 0 {
                return found
            }
        }
    }
    return 0
}

fun cc_kind(os: &string) -> string {
    switch os {
    case "windows":
        return "mingw"
    case "android":
        return "ndk"
    case "web":
        return "emcc"
    case "macos", "ios":
        return "xcode"
    case "linux":
        return "gnu"
    }
    return ""
}

fun cc_platforms(alias: &string) -> string {
    switch alias {
    case "mingw":
        return "windows"
    case "ndk":
        return "android"
    case "emcc":
        return "web"
    case "xcode":
        return "macos ios"
    case "gnu":
        return "linux"
    }
    return ""
}

fun cc_hint(alias: &string) -> string {
    switch alias {
    case "mingw":
        return (kc_english() ? "llvm-mingw with Clang for the target architecture" : "llvm-mingw с Clang для целевой архитектуры").clone()
    case "ndk":
        return (kc_english() ? "Android NDK. Set ANDROID_NDK_HOME to the NDK directory or ANDROID_HOME to the SDK containing ndk/ (Android Studio → SDK Manager → NDK)" : "Android NDK: ANDROID_NDK_HOME=папка NDK или ANDROID_HOME с ndk/ внутри (Android Studio → SDK Manager → NDK)").clone()
    case "emcc":
        return (kc_english() ? "emcc from emsdk (source emsdk_env.sh) or EMSDK pointing to the emsdk directory" : "emcc из emsdk (source emsdk_env.sh) или EMSDK=папка emsdk").clone()
    case "xcode":
        return (kc_english() ? "Xcode requires macOS (xcrun, clang)" : "Xcode — только на macOS (xcrun, clang)").clone()
    case "gnu":
        return (kc_english() ? "Clang with the target Linux libraries" : "Clang с библиотеками целевой архитектуры Linux").clone()
    }
    return ""
}

fun cc_cross() -> int {
    os := tc_text(13, 0)
    arm := tc_text(14, 0) == "arm64"
    cpu := arm ? "aarch64" : "x86_64"
    switch os {
    case "web":
        if info_on_path("emcc") {
            return tc_native_text("emcc")
        }
        sdk := kc_path_environment(tc_native_text("EMSDK"))
        if kc_cv_text_size(sdk) != 0 {
            file := package_child(sdk, "upstream/emscripten/emcc")
            if kc_path_kind(file) == 1 {
                return tc_native_text(cc_quote_path(file))
            }
        }
    case "android":
        triple := "{cpu}-linux-android29"
        driver := "{triple}-clang"
        if info_on_path(&driver) {
            return tc_native_text(&driver)
        }
        if bin := cc_android_clang(); bin != 0 {
            return tc_native_text("{cc_quote_path(bin)} --target={triple}")
        }
    case "macos", "ios":
        if tr_text(kc_cli_host(true)) != "macos" {
            return 0
        }
        if os == "ios" {
            if !info_on_path("xcrun") {
                return 0
            }
            return tc_native_text(arm ? "xcrun -sdk iphoneos clang -arch arm64 -miphoneos-version-min=13.0" :
                "xcrun -sdk iphonesimulator clang -arch x86_64 -mios-simulator-version-min=13.0")
        }
        if info_on_path("clang") {
            return tc_native_text(arm ? "clang -arch arm64" : "clang -arch x86_64")
        }
    case "windows":
        driver := "{cpu}-w64-mingw32-clang"
        return info_on_path(&driver) ? tc_native_text(&driver) : 0
    case "linux":
        triple := "{cpu}-linux-gnu"
        driver := "{triple}-clang"
        if info_on_path(&driver) {
            return tc_native_text(&driver)
        }
        if info_on_path("clang") {
            return tc_native_text("clang --target={triple}")
        }
    }
    return 0
}

fun cc_resolve(option: int) -> int {
    alias := tr_text(option)
    platforms := cc_platforms(&alias)
    if platforms.len == 0 {
        return option
    }
    os := tc_text(13, 0)
    if cc_kind(&os) != alias {
        cli_fatal((kc_english() ? "C compiler '{alias}' targets {platforms}, expected {os}" : "компилятор C «{alias}» собирает под {platforms} — не под {os}"))
    }
    driver := cc_cross()
    if driver == 0 {
        arch := tc_text(14, 0)
        cli_fatal((kc_english() ? "C compiler '{alias}' for {os} ({arch}) unavailable. Install {cc_hint(&alias)}" : "компилятор C «{alias}» под {os} ({arch}): здесь его нет — {cc_hint(&alias)}"))
    }
    return driver
}

fun cc_driver() -> int {
    if option := cc_explicit(); option != 0 {
        return cc_resolve(option)
    }
    if tc_text(13, 0) != tr_text(kc_cli_host(true)) || tc_text(14, 0) != tr_text(kc_cli_host(false)) {
        if cross := cc_cross(); cross != 0 {
            return cross
        }
    }
    env := kc_path_environment(tc_native_text("CC"))
    return kc_cv_text_size(env) != 0 ? env : tc_native_text("cc")
}

fun cc_native_query(command, option, value: int) -> int {
    when build.os != "web" {
        args := kc_cli_args()
        defer kc_cli_release(args)
        if command != 0 {
            kc_cli_push(args, command)
        } else {
            kc_command_words(args, cc_driver())
        }
        kc_cli_push(args, option)
        if value != 0 {
            kc_cli_push(args, value)
        }
        result := kc_cli_capture(args, 0)
        return kc_cli_result(result, 0) == 0 ? kc_cli_result(result, 1) : 0
    }
    return 0
}

