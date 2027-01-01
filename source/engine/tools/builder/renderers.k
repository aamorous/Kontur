package builder

import "std:strings"

struct RendererChoice {
    selector, chain: string
}

fun renderer_ids() -> list[string] {
    return {
        "gl", "gl2", "gles", "gles2", "vulkan", "d3d11", "d3d12", "metal", "webgl1", "webgl2", "webgpu", "noop"
    }
}

fun renderer_reserved(name: &string) -> bool {
    return name == "renderer" || name == "renderer_chain" || strings.starts(name, "renderer_")
}

fun renderer_has(chain, name: &string) -> bool {
    return strings.contains(",{chain},", ",{name},")
}

fun renderer_preset(target, name: &string) -> RendererChoice or string {
    if !supported(target, name) {
        return fail "renderer {name} is not available for {target}"
    }
    chain := name.clone()
    if name == "native" {
        chain = target == "windows" ? "d3d12,d3d11,gl,gl2" : target == "android" ? "vulkan,gles,gles2" : target == "linux" ? "vulkan,gl,gl2" : "metal"
    } else if name == "gl" {
        chain = "gl,gl2"
    } else if name == "gles" {
        chain = "gles,gles2"
    } else if name == "webgl2" {
        chain = "webgl2,webgl1"
    }
    return ok {selector: name.clone(), chain: chain}
}

fun renderer_array(target: &string, items: &list[Atom]) -> RendererChoice or string {
    if items.len == 0 {
        return fail "renderers.{target}: expected a nonempty renderer array"
    }
    names: list[string]
    seen: map[string, bool]
    for item in &items {
        if item.kind != AtomKind.Text || item.text == "native" || !supported(target, item.text) {
            return fail "renderers.{target}: expected concrete renderers supported on {target}"
        }
        if seen.has(item.text) {
            return fail "renderers.{target}: duplicate renderer {item.text}"
        }
        seen[item.text] = true
        names.push(item.text.clone())
    }
    chain := strings.join(&names, ",")
    selector := names[0].clone()
    if names.len > 1 {
        if target == "linux" {
            if chain == "gles,gles2" {
                selector = "gles"
            } else {
                for name in &names {
                    if name != "vulkan" && name != "gl" && name != "gl2" {
                        return fail "renderers.linux: use desktop GL/Vulkan, or exactly [\"gles\", \"gles2\"]"
                    }
                }
                selector = "native"
            }
        } else if target == "windows" || target == "android" {
            selector = "native"
        } else {
            return fail "renderers.{target}: multiple renderers are not supported on this platform"
        }
    }
    return ok {selector: selector, chain: chain}
}

fun manifest_renderer(values: *map[string, Value], target: &string) -> RendererChoice or string {
    key := "renderers.{target}"
    value := &values[key]
    if value.atom.kind == AtomKind.Text {
        return renderer_preset(target, value.atom.text)
    }
    if value.atom.kind != AtomKind.Array {
        return fail "{key}: expected a renderer string or array of renderer strings"
    }
    return renderer_array(target, value.items)
}

fun selected_renderer(data: *Manifest, target, override: &string) -> RendererChoice or string {
    if override != "" {
        return renderer_preset(target, override)
    }
    return ok {selector: data.renderers[target].clone(), chain: data.renderer_chains[target].clone()}
}

fun renderer_flags(chain: &string) -> list[string] {
    out: list[string] = {"-Drenderer_chain={chain}"}
    for name in &renderer_ids() {
        out.push("-Drenderer_{name}={renderer_has(chain, name)}")
    }
    return out
}
