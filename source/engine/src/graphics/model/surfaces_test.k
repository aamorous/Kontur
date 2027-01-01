package model

import "engine:internal/gfx"

// Deliberate tail padding and arrays exercise both uniform copy paths.
@align(16)
struct SurfaceTestSettings {
    tint: vec4[2]
    value: u32
}

@align(16)
struct SurfaceTestOther {
    tint: vec4[2]
    value: u32
}

@test fun surfaces_snapshot_on_change_without_copying_padding_or_splitting_identical_updates() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.active = true
    r.camera = camera_look({0, 0, 4}, {}, 60, 0.1, 100)
    base := cube(*r)?
    copy := share_geometry(*r, base)
    allocation := r.meshes[base].allocation
    settings := SurfaceTestSettings{value: 42}
    data := parameter_data(settings)?
    assert(data.spans.len == 1 && data.spans[0].start == 0 && data.spans[0].end == 36)
    assert(data.bytes.len == 48)
    for i in 36..48 {
        assert(data.bytes[i] == 0)
    }
    // Exercise descriptor and parameter ownership without creating a driver
    // pipeline from arbitrary bytecode. Recording is covered by device tests.
    program := r.surfaces.programs.add({references: 1, parameters: true})
    data.program = program
    material := r.surfaces.materials.add(data)
    r.meshes[copy].material = material
    release_mesh(*r, base)?
    assert(r.allocations[allocation].references == 1)
    switch update_parameters(*r, copy, SurfaceTestOther{}) {
    case ok:
        return fail "shader.update accepted a different uniform type"
    case fail:
    }
    begin(*r, 256, 256)
    draw(*r, copy, position: {-1, 0, 0})?
    update_parameters(*r, copy, settings)?
    draw(*r, copy, rotation: {0, 90, 0})?
    assert(r.queue.len == 2 && r.queue[0].surface == r.queue[1].surface)
    assert(r.surfaces.versions.len == 1 && r.surfaces.storage.len == 0)
    settings.value = 73
    update_parameters(*r, copy, settings)?
    draw(*r, copy, position: {1, 0, 0}, two_sided: true)?
    assert(r.queue.len == 3 && r.queue[2].surface != r.queue[0].surface)
    assert(r.surfaces.versions.len == 2 && r.surfaces.written == 48)
    assert(r.surfaces.versions[0].start == 0 && r.surfaces.versions[1].start == -1)
    assert(r.surfaces.versions[1].needed == 4)
    assert(r.surfaces.storage[32] == 42 && r.surfaces.materials[material].bytes[32] == 73)
    switch release_mesh(*r, copy) {
    case ok:
        return fail "queued mesh was released"
    case fail:
    }
    begin(*r, 256, 256)
    assert(r.surfaces.versions.len == 0 && r.surfaces.written == 0)
    slice := submesh(*r, copy, 0, 1)?
    assert(r.surfaces.programs[program].references == 2)
    settings.value = 19
    update_parameters(*r, slice, settings)?
    assert(r.surfaces.materials[material].bytes[32] == 73)
    release_mesh(*r, copy)?
    assert(!r.surfaces.materials.has(material) && r.surfaces.programs[program].references == 1)
    release_mesh(*r, slice)?
    assert(!r.allocations.has(allocation) && !r.surfaces.programs.has(program))
    return ok
}

@test fun implicit_scene_refuses_reentrancy_and_invalidates_handles_on_device_restart() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    open_scene(gpu, compact: true)?
    defer close_scene()
    first := cube()?
    old := texture(1, 1, {255, 255, 255, 255})?
    switch open_scene(gpu) {
    case ok:
        return fail "nested implicit scene"
    case fail:
    }
    switch draw(first) {
    case ok:
        return fail "draw outside a frame"
    case fail:
    }
    with_scene(fun(r: *Renderer) -> void or string {
        assert(implicit_scene_busy)
        _ = cube(*r)?
        return ok
    })?
    assert(!implicit_scene_busy)
    close_scene()
    open_scene(gpu, compact: true)?
    second := cube()?
    assert(first != second)
    begin_scene(256, 256)
    look_at({0, 0, 4}, {})
    assert(implicit_scene.matrix == view_projection(camera_look({0, 0, 4}, {}), 256, 256))
    switch draw(second, texture: old) {
    case ok:
        return fail "device restart preserved a stale texture"
    case fail:
    }
    switch draw(first) {
    case ok:
        return fail "draw after closing a scene"
    case fail:
    }
    draw(second, scale: {1, 1, 1})?
    assert(stats().queued == 1)
    look_at({4, 0, 4}, {})
    assert(implicit_scene.camera.eye.x == 0)
    begin_scene(256, 256)
    assert(implicit_scene.camera.eye.x == 4)
    return ok
}

@test fun scene_texture_checks_size_and_retains_queued_uploads() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    open_scene(gpu, compact: true)?
    defer close_scene()
    switch texture(1, 1, {255, 255, 255}) {
    case ok:
        return fail "short RGBA input"
    case fail:
    }
    switch texture(9223372036854775807, 4, {}) {
    case ok:
        return fail "overflowing RGBA input"
    case fail:
    }
    image := texture(1, 1, {255, 128, 255, 255}, mipmaps: true)?
    box := cube()?
    look_at({0, 0, 4}, {})
    begin_scene(256, 256)
    draw(box, texture: image)?
    switch release_mesh(*implicit_scene, box) {
    case ok:
        return fail "queued geometry was released"
    case fail:
    }
    switch release_texture(image) {
    case ok:
        return fail "queued texture was released"
    case fail:
    }
    begin_scene(256, 256)
    release_texture(image)?
    switch draw(box, texture: image) {
    case ok:
        return fail "draw accepted a stale texture"
    case fail:
    }
    return ok
}
