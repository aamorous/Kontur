package app3d

import "engine:internal/gfx"
import "engine:model"
import "engine:viewport"
import "backends:stream"

// One scene in an existing Canvas driver. The application can load textures
// during open and release them during close. No renderer references escape.
pub fun extension(open: fun(&gfx.Device) -> void or string, close: fun(&gfx.Device), instance_bytes: u32, uniform_bytes: u32 = 16384, resources: u32 = 256, index_bytes: u32 = 0, prepare: fun(&gfx.Device, &viewport.View) -> void or string = prepare_scene) -> stream.Extension {
    return {
        uniform_bytes: uniform_bytes, instance_bytes: instance_bytes, resources: resources, index_bytes: index_bytes,
        open: open, close: close, prepare: prepare, before: record_scene, composite: composite_scene, depth: model.scene_depth
    }
}

// Editors can supply a camera whose centre and scale differ from the window.
pub fun view(camera: &model.Camera, width, height: f32, pixel_height: f32 = 0) {
    model.set_camera(camera)
    model.begin_scene(width, height, pixel_height)
}

file fun prepare_scene(gpu: &gfx.Device, v: &viewport.View) -> void or string = model.prepare_scene(v)

file fun record_scene(gpu: &gfx.Device, v: &viewport.View) -> void or string = model.record_scene(v)

file fun composite_scene(gpu: &gfx.Device, v: &viewport.View) -> void or string = model.composite_scene(v)
