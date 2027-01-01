// The ordinary application web pipeline. CAD supplies its own shell in platform/web;
// other apps use this canvas shell or a project-owned tools/web.html template.
package builder

import "std:json"
import "std:strings"
import "std:fmt"

fun web_application_html(title: &string) -> string {
    return "<!doctype html>\n<html><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1,viewport-fit=cover\"><title>{xml(title)}</title>\n<style>html,body{{margin:0;width:100%;height:100%;overflow:hidden;background:#171d18}}canvas{{display:block;width:100%;height:100%;touch-action:none}}#status{{position:fixed;inset:1rem;color:#eee;font:16px system-ui;white-space:pre-wrap;pointer-events:none}}</style>\n<canvas id=\"canvas\" tabindex=\"0\"></canvas><div id=\"status\">Loading…</div>\n<script>const canvas=document.getElementById('canvas'),status=document.getElementById('status');var Module={{canvas,arguments:[...new URLSearchParams(location.search)].map(([k,v])=>k+'='+v),print:console.log,printErr:console.error,onRuntimeInitialized:()=>{{status.textContent='';canvas.focus()}},onAbort:reason=>{{status.textContent=String(reason)}}}};canvas.addEventListener('contextmenu',e=>e.preventDefault());</script><script src=\"qet.js\"></script></html>\n"
}

// Asset inputs are linker arguments. Keep them out of SDK probes, LLVM
// compilation and the C/C++ analyzer. Use separate argv words so spaces,
// non-ASCII paths and Emscripten's escaped @ survive intact.
fun web_link_assets(command: *list[string], selected: &list[string], out: &string) -> void or string {
    if selected.len == 0 {
        remove("{out}/qet.data")?
    }
    command.push("--asset-mode")
    command.push("none")
    for relative in &selected {
        file := strings.replace("{out}/assets/{relative}", "@", "@@")
        path := strings.replace(relative, "@", "@@")
        command.push("--c-flag")
        command.push("--preload-file")
        command.push("--c-flag")
        command.push("{file}@/assets/{path}")
    }
    return ok
}

fun web_manifest(data: *Manifest) -> string {
    w := &data.web
    icons := w.icon == "" ? "[]".clone() : "[{{\"src\":{json.encode(w.icon)},\"sizes\":\"any\",\"type\":\"image/svg+xml\",\"purpose\":\"any maskable\"}}]"
    return "{{\"id\":\"./\",\"name\":{json.encode(data.title)},\"short_name\":{json.encode(w.short_name)},\"description\":{json.encode(w.description)},\"start_url\":\"./\",\"scope\":\"./\",\"display\":{json.encode(w.display)},\"orientation\":{json.encode(w.orientation)},\"theme_color\":{json.encode(w.theme_color)},\"background_color\":{json.encode(w.background_color)},\"icons\":{icons}}}\n"
}

fun web_build_application(data: *Manifest, selected: *list[string], flags: *list[string]) -> void or string {
    out := options.out.clone()
    environment := clean_environment({"CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH"})?
    defer {
        _ = restore_environment(&environment)
    }
    command: list[string] = {options.compiler.clone(), "build-source", game_directory(), "--os", "web", "--cc", options.cc == "" ? "emcc" : options.cc.clone(), "-Drenderer={options.renderer}"}
    web_link_assets(*command, selected, &out)?
    append_flags(*command, *flags)
    command.push("-o")
    stem := artifact_stem(data.output_name)
    command.push("{out}/{stem}.js")
    run(*command)?
    html := web_application_html(data.title)
    template := project_path("platform/web/web.html", "tools/web.html")
    if kind(&template) == 1 {
        html = read(&template)?
        for name in &list[string] {
            "js", "wasm", "data"
        } {
            html = strings.replace(&html, "voxel.{name}", "qet.{name}")
        }
        for name in &list[string] {
            "icon.svg", "manifest.webmanifest", "service-worker.js"
        } {
            source := project_path("platform/web/{name}", "tools/{name}")
            if kind(&source) == 1 {
                text := read(&source)?
                for extension in &list[string] {
                    "js", "wasm", "data"
                } {
                    text = strings.replace(&text, "voxel.{extension}", "qet.{extension}")
                }
                if name != "manifest.webmanifest" || data.web.short_name == "" {
                    for extension in &list[string]{"js", "wasm", "data"} {
                        text = strings.replace(&text, "qet.{extension}", "{stem}.{extension}")
                    }
                    write("{out}/{name}", &text)?
                }
            }
        }
    }
    if data.web.short_name != "" {
        write("{out}/manifest.webmanifest", web_manifest(*data))?
        if data.web.icon != "" {
            icon := read(project_path("platform/web/{data.web.icon}", "tools/{data.web.icon}"))?
            write("{out}/{data.web.icon}", &icon)?
        }
        if !strings.contains(&html, "manifest.webmanifest") {
            html = strings.replace(&html, "<html>", "<html><link rel=\"manifest\" href=\"manifest.webmanifest\">")
        }
    }
    for extension in &list[string]{"js", "wasm", "data"} {
        html = strings.replace(&html, "qet.{extension}", "{stem}.{extension}")
    }
    html = store_web_html(data.store, &html)?
    write("{out}/index.html", &html)?
    fmt.println("Serve {out} over HTTP; open index.html")
    return ok
}
