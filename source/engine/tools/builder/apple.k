package builder

import "std:strings"
import "std:os"
import "std:fmt"

fun xml(text: &string) -> string {
    out := strings.replace(text, "&", "&amp;")
    out = strings.replace(&out, "<", "&lt;")
    out = strings.replace(&out, ">", "&gt;")
    out = strings.replace(&out, "\"", "&quot;")
    return strings.replace(&out, "'", "&#x27;")
}

fun plist(key, value: &string) -> string {
    return "<key>{key}</key><string>{xml(value)}</string>\n"
}

fun desktop_build(data: *Manifest, selected: *list[string], flags: *list[string]) -> void or string {
    target := (options.target).clone()
    arch := (options.arch).clone()
    if arch == "" {
        arch = target == "ios" || (target == "macos" && host_arch() == "arm64") ? "arm64" : "x64"
    }
    if target == "ios" && arch != "arm64" {
        return fail "iOS device builds require --arch arm64"
    }
    out := (options.out).clone()
    stem := artifact_stem(data.output_name)
    binary := "{out}/{stem}.exe"
    bundle := "{out}/{artifact_bundle(data.output_name)}"
    if target != "windows" {
        contents := target == "macos" ? "{bundle}/Contents" : bundle
        binaries := target == "macos" ? "{contents}/MacOS" : contents
        mkdir(binaries)?
        binary = "{binaries}/{stem}"
        info := ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n").clone()
        info.push(plist("CFBundleExecutable", &stem))
        info.push(plist("CFBundleIdentifier", data.bundle_id))
        info.push(plist("CFBundleName", data.title))
        info.push(plist("CFBundlePackageType", "APPL"))
        info.push(plist("CFBundleVersion", "{data.version_code}"))
        info.push(plist("CFBundleShortVersionString", data.version))
        info.push("<key>NSHighResolutionCapable</key><true/>\n")
        if target == "ios" {
            info.push("<key>LSRequiresIPhoneOS</key><true/><key>MinimumOSVersion</key><string>15.0</string><key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array><key>UILaunchScreen</key><dict/><key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/><key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict><key>UISceneConfigurationName</key><string>Default Configuration</string><key>UISceneDelegateClassName</key><string>_wnd_scene_delegate</string></dict></array></dict></dict>\n")
        } else {
            info.push(plist("LSMinimumSystemVersion", "14.0"))
        }
        info.push("</dict></plist>\n")
        write("{contents}/Info.plist", &info)?
        resources := target == "macos" ? "{contents}/Resources" : contents
        mkdir(resources)?
        remove_tree("{resources}/assets")?
        for relative in &selected {
            copy("{out}/assets/{relative}", "{resources}/assets/{relative}")?
        }
        names := list_dir(&out)?
        for name in &names {
            if strings.ends(name, ".txt") && strings.contains(name, "-") {
                copy("{out}/{name}", "{resources}/{name}")?
            }
        }
    }
    command: list[string] = { (options.compiler).clone(), "build-source", game_directory(), "--os", (target).clone(), "--arch", arch, "-Drenderer={options.renderer}"}
    if options.cc != "" {
        command.push("--cc")
        command.push((options.cc).clone())
    }
    if options.d3d12_dxbc {
        command.push("-Dd3d12_dxbc=true")
    }
    if target != "windows" {
        binary_shaders := false
        if !options.metal_source && which("xcrun") != "" {
            args: list[string] = {"xcrun", "-sdk", target == "ios" ? "iphoneos" : "macosx", "metal", "--version"}
            switch capture(*args, "{out}/metal-tools.log") {
            case ok:
                binary_shaders = true
            case fail:
                binary_shaders = false
            }
        }
        command.push("-Dmetal_binary={binary_shaders}")
    }
    append_flags(*command, *flags)
    command.push("-o")
    command.push((binary).clone())
    run(*command)?
    if options.sign != "" {
        sign: list[string] = {"codesign", "--force", "--sign", (options.sign).clone(), (bundle).clone()}
        run(*sign)?
    }
    if options.check {
        if target != host_os() {
            return fail "--check requires the target OS; iOS: install the signed bundle on a device"
        }
        check: list[string] = { (binary).clone(), "--check"}
        run(*check)?
    }
    fmt.println(target == "windows" ? binary : bundle)
    return ok
}
