package model

import "std:math"

@test fun contact_projection_accepts_both_windings_and_discards_edge_on_views() {
    patch := ContactShadow{corners: {{0.2, 0.1}, {0.7, 0.2}, {0.9, 0.7}, {0.1, 0.6}}}
    for pass in 0..2 {
        edges := contact_edges(patch) or vec4[4]{}
        for i, row in &edges {
            for j in 0..4 {
                p := patch.corners[(i + j) % 4]
                distance := row.x * p.x + row.y * p.y + row.z
                assert(j < 2 ? math.abs(distance) < 0.00001 : distance > 0)
            }
        }
        save := patch.corners[0]
        patch.corners[0] = patch.corners[2]
        patch.corners[2] = save
    }
    patch.corners[2] = patch.corners[1]
    assert(contact_edges(patch) == none)
    assert(contact_edges({}) == none)
}

@test fun contact_shadow_on_solid_sky_keeps_colour_and_crop_without_a_texture() {
    r := empty_renderer()
    r.sky_top = {0.9, 0.8, 0.7, 1}
    r.sky_bottom = r.sky_top
    r.backplate.contact = {corners: {{0.2, 0.2}, {0.8, 0.2}, {0.8, 0.8}, {0.2, 0.8}},
        softness: 0.15, opacity: 0.25, round: true}
    frame := sky_frame(&r, {0.5, 0, 2, 2})
    assert(!has_plate(&r) && frame.top == r.sky_top && frame.bottom == r.sky_bottom)
    assert(frame.ray_forward == vec4{0.75, 0.5, 0.25, 0})
    assert(frame.ray_up.w == 0.15 && frame.source.w == 1)
    r.camera = camera_look({3, 17, -6}, {9, 26, 25}, 67)
    begin(*r, 960, 600)
    r.atmosphere.enabled = true
    assert(sky_frame(&r).ray_forward.w >= 1)
    r.atmosphere.enabled = false
    r.backplate = {}
    assert(sky_frame(&r).ray_forward == vec4{})
}

@test fun shadow_depth_tracks_scene_scale_and_keeps_front_and_back_casters() {
    direction := normalized(vec3{-0.4, -0.6, -0.8})
    for scale in &f32[3] {
        0.01, 1, 1000
    } {
        camera := camera_iso({}, 20 * scale)
        matrix, radius, texel := sun_view(camera, direction, 800, 600, 1024)
        assert(math.abs(texel * 1024 - radius * 2) < radius * 0.0001)
        for sign in &f32[3] {
            -1, 0, 1
        } {
            point := direction * (radius * sign * 1.5)
            depth := math.dot(matrix.z, vec4{point.x, point.y, point.z, 1})
            assert(depth > 0.25 && depth < 0.75)
        }
    }
}

@test fun perspective_shadow_area_can_cover_a_street_with_a_close_camera_target() {
    city := camera_look({-15, 2, 0}, {-14, 2, 0}, 60)
    direction := normalized(vec3{-0.5, -0.7, -0.3})
    _, radius, texel := sun_view(city, direction, 720, 405, 1024, 52)
    assert(radius == 52 && texel * 1024 == 104)
    plan := camera_iso({}, 5)
    _, before, _ := sun_view(plan, direction, 720, 405, 1024)
    _, after, _ := sun_view(plan, direction, 720, 405, 1024, 52)
    assert(after == before)
}

@test fun panoramic_sky_uses_the_current_rolled_camera_and_magnifier_crop() {
    r := empty_renderer()
    r.camera = camera_look({3, 17, -6}, {9, 26, 25}, 67)
    r.camera.roll = 22
    begin(*r, 960, 600)
    assert(sky_frame(&r).ray_forward.w == 0)
    r.atmosphere.enabled = true
    frame := sky_frame(&r)
    lens := sky_frame(&r, {0.3, 0.2, 2.5, 3})
    centre := ray(r.camera, {624, 240}, 960, 600) or Ray{}
    point := ray(r.camera, {720, 200}, 960, 600) or Ray{}
    assert(math.length(normalized(lens.ray_forward.xyz) - centre.direction) < 0.00001)
    direction := normalized(lens.ray_forward.xyz + lens.ray_right.xyz * 0.5 + lens.ray_up.xyz * 0.4)
    assert(math.length(direction - point.direction) < 0.00001)
    offscreen := normalized(frame.ray_forward.xyz + frame.ray_right.xyz * 0.5 + frame.ray_up.xyz / 3)
    assert(math.length(offscreen - direction) < 0.00001)
}

@test fun reflected_sky_meets_an_oblique_mirror_at_every_corner() {
    r := empty_renderer()
    r.camera = camera_look({0.5, 1.7, 1}, {0, 0, -2}, 69)
    r.atmosphere.enabled = true
    r.atmosphere.parallax = {0.043, 0.302}
    c := vec3{0.8, 1.814, 0.5}
    x := vec3{0.08, 0, 0.04}
    y := vec3{0.005, 0.032, -0.01}
    m := reflected_view(r.camera.eye, c, x, y, 65) or PlaneView{}
    sky := projected_sky(&r, m.matrix)
    assert(sky.ray_right.w == r.atmosphere.parallax.x && sky.ray_up.w == r.atmosphere.parallax.y)
    for u in &f32[3] {
        -1, 0, 1
    } {
        for v in &f32[3] {
            -1, 0, 1
        } {
            expected := normalized(c - x * u + y * v - m.eye)
            ray := normalized(sky.ray_forward.xyz + sky.ray_up.xyz * v + sky.ray_right.xyz * u)
            assert(math.length(ray - expected) < 0.00001)
        }
    }
}

@test fun water_sky_rolls_with_its_mirrored_camera() {
    r := empty_renderer()
    r.camera = camera_look({2.81, 3.7, -5.2}, {0.236, 0, 1.33}, 70)
    r.camera.roll = 13
    begin(*r, 984, 580)
    r.atmosphere.enabled = true
    m := water_view(r.matrix, r.camera.eye, 0) or PlaneView{}
    a := sky_frame(&r, {0, 0, REFLECTION_CROP, REFLECTION_CROP})
    b := projected_sky(&r, m.matrix)
    for p in &vec2[3] {
        {
            0, 0
        }, {-0.8, 0.46}, {0.3, -0.53}
    } {
        u := a.ray_forward.xyz - a.ray_right.xyz * p.x + a.ray_up.xyz * p.y
        v := b.ray_forward.xyz + b.ray_right.xyz * p.x + b.ray_up.xyz * p.y
        assert(math.length(u * vec3{1, -1, 1} - v) < 0.00001)
    }
}

@test fun shadow_follows_the_sun_across_the_frustum() {
    m := view_projection(camera_look({0, 0, 0}, {0, 0, -1}, 90, 0.02, 100), 1, 1)
    shape := Instance{m0: {1, 0, 0, 0}, m1: {0, 1, 0, 0}, m2: {0, 0, 1, 0}}
    at := vec3{10, 1, -3}
    side := vec3{0.4, 0.4, 0.4}
    assert(shadow_reaches(m, {-1, -0.2, 0}, at, side, shape, 0.1))
    assert(!shadow_reaches(m, {1, -0.2, 0}, at, side, shape, 0.1))
    assert(!shadow_reaches(m, {0, -1, 0}, at, side, shape, 0.1))
    assert(shadow_reaches(m, {0, -1, 0}, {4, 1, -3}, side, shape, 0.4))
    assert(!shadow_reaches(m, {0, -1, 0}, {4, 1, -3}, side, shape, 0.02))
    flipped := Instance{m0: {0, 0, -24, 0}, m1: {0, 1.3, 0, 0}, m2: {0.2, 0, 0, 0}}
    assert(shadow_reaches(m, {0, -1, 0}, at, side, flipped, 0.1))
    assert(!shadow_reaches(m, {0, 1, 0}, {0, 0, 4}, side, shape, 0.1))
    assert(shadow_reaches(m, {0, 0, -1}, {0, 0, 4}, side, shape, 0.1))
}

@test fun shadow_sweep_needs_a_common_time_inside_every_plane() {
    m := view_projection(camera_look({0, 0, 0}, {0, 0, -1}, 90, 0.02, 100), 1, 1)
    shape := Instance{m0: {1, 0, 0, 0}, m1: {0, 1, 0, 0}, m2: {0, 0, 1, 0}}
    half := vec3{0.15, 0.15, 0.15}
    // Starting on the right, the caster is below the bottom of the
    // screen well before it can enter from the side.
    assert(!shadow_reaches(m, {-1, -1, 0}, {10, 0, -3}, half, shape, 0.05))
    assert(shadow_reaches(m, {-1, -1, 0}, {10, 6, -3}, half, shape, 0.05))
    assert(shadow_reaches(m, {-1, -1, 0}, {10, 3, -3}, half, shape, 0.4))
    assert(!shadow_reaches(m, {-1, -1, 0}, {10, 3, -3}, half, shape, 0.05))
    assert(!shadow_reaches(m, {-0.05, 0, -1}, {150, 0, -90}, half, shape, 0.15))
}

@test fun rolled_views_keep_casters_with_a_known_visible_point() {
    shape := Instance{m0: {0.8, 0, -1, 0}, m1: {0, 1.3, 0, 0}, m2: {-0.6, 0, -1.5, 0}}
    half := vec3{0.5, 0.7, 0.9}
    local := -half
    offset := vec3{dot(local, shape.m0.xyz), dot(local, shape.m1.xyz), dot(local, shape.m2.xyz)}
    for camera in 0..2 {
        eye := vec3{-3528, 84, -5877}
        c := camera_look(eye, eye + vec3{0, 0, -2}, 52, 0.043, 234)
        c.roll = 33
        if camera == 1 {
            c.fov, c.size = 0, 7
        }
        m := view_projection(c, 1920, 1080)
        for n in 0..360 {
            travel := normalized({math.cos(radians(f32(n))), -0.61, math.sin(radians(f32(n)))})
            for d in &f32[4] {
                0.2, 4, 17, 83
            } {
                receiver := eye - vec3{0, 0, d}
                caster := receiver - offset - travel * (d + 6)
                assert(shadow_reaches(m, travel, caster, half, shape, 0.013))
            }
        }
    }
}

@test fun distant_fog_reaches_the_sky_only_with_the_horizon_band_enabled() {
    r := empty_renderer()
    r.camera = camera_look({0, 1.6, 0}, {0, 1.6, -1}, 65)
    r.atmosphere.enabled = true
    begin(*r, 1200, 600)
    fog(*r, {0.21, 0.32, 0.44, 0.83})
    r.atmosphere.skyline = {0.7, 0.018}
    r.atmosphere.terrain = {0.01, -0.007, 0.02, 1}
    r.atmosphere.parallax = {-0.3, 0.2}
    assert(sky_frame(&r).terrain == r.atmosphere.terrain)
    assert(sky_frame(&r).ray_right.w == -0.3)
    assert(backdrop(&r, {0, 0, 1200, 600}, {0, 0, 1, 1}, {}).terrain == r.atmosphere.terrain)
    assert(sky_frame(&r).skirt.w == 0)
    r.atmosphere.fog_skirt = true
    assert(sky_frame(&r).skirt == r.fog_color)
    assert(sky_frame(&r, {0.2, 0.47, 3, 4}).skirt == r.fog_color)
    assert(backdrop(&r, {0, 0, 1200, 600}, {0, 0, 1, 1}, {}).skirt == r.fog_color)
    r.atmosphere.skyline = {}
    assert(sky_frame(&r).skirt.w == 0)
    r.atmosphere.sky_fog = 0.66
    assert(sky_frame(&r).skirt == r.fog_color)
    assert(sky_frame(&r).sky_effects.w == 0.66)
    assert(backdrop(&r, {0, 0, 1200, 600}, {0, 0, 1, 1}, {}).sky_effects.w == 0.66)
    r.atmosphere.sky_fog = 1.8
    assert(sky_frame(&r).sky_effects.w == 1)
    r.atmosphere.skyline = {0.8, 0.014}
    assert(sky_frame(&r).sky_effects.w == 0.014)
}
