package lightbake

import "scenery"
import "std:math"
import f "lightfield"

@test fun prune_only_fully_hidden_faces() {
    set: scenery.Set
    scenery.box(*set, {0, 1, 0}, {2, 2, 2}, {1, 1, 1, 1}, {0, 33, 0})
    scenery.box(*set, {5, 1, 0}, {2, 2, 2}, {1, 1, 1, 1}, cutoff: 10)
    scenery.box(*set, {-5, 1, 0}, {2, 2, 2}, {1, 1, 1, 0.5})
    boxes := solids(&set)
    assert(boxes.len == 1)
    face := f.Face{at: {-0.5, 1, -0.5}, across: {1, 0, 0}, down: {0, 0, 1}, normal: {0, 1, 0}}
    assert(hidden(face, 8, &boxes, {}))
    assert(!hidden(face, 0, &boxes, {}))
    face.across.x = 1.74
    assert(!hidden(face, 8, &boxes, {}))
    assert(hidden(face, 8, &boxes, {center: {0, -1, 0}, half: {4, 1, 4}}))
    assert(!hidden(face, 8, &boxes, {center: {0, -1, 0}, half: {4, 3, 4}}))
}

@test fun baked_lamp_is_one_sided_shadowed_and_finite() -> void or string {
    set: scenery.Set
    scenery.box(*set, {0, 1, 0}, {1, 0.3, 1}, {1, 1, 1, 1})
    tree := geometry(&set)?
    lamps: list[Lamp] = {{at: {0, 2, 0}, color: {1, 0.54, 0.27}, radius: 4}}
    up := vec3{0, 1, 0}
    sky := vec3{0.5, 0.5, 0.5}
    assert(incident(&tree, {}, up, 0.5, &lamps) == sky)
    assert(incident(&tree, {0, 2, 0}, up, 0.5, &lamps) == sky)
    assert(incident(&tree, {0, 1.5, 0}, -up, 0.5, &lamps) == sky)
    assert(incident(&tree, {0, -7, 0}, up, 0.5, &lamps) == sky)
    direct := incident(&tree, {0, 1.5, 0}, up, 0.5, &lamps)
    assert(direct.x > direct.y && direct.y > direct.z && direct.z > 0.5)
    return ok
}

@test fun chart_interpolation_keeps_color_and_single_texels() {
    sky := vec3{1, 0.64, 0.87}
    assert(interp({sky}, 1, 1, 0.56, 0.88) == sky)
    mid := interp({sky, {}, {}, sky}, 2, 2, 0.5, 0.5)
    assert(math.length(mid - 0.5 * sky) < 0.0001)
}

@test fun transformed_prop_casts_only_at_its_world_location() -> void or string {
    g: ShadowMesh
    pts: list[vec3] = {{-1, 0, -1}, {1, 0, -1}, {0, 0, 1}}
    caster(*g, &pts, {0, 1, 2}, {position: {5, 1, 2}, rotation: {0, 90, 0}, scale: {2, 1, 1}})?
    assert(math.length(g.positions[0] - vec3{4, 1, 4}) < 0.0001)
    lamps: list[Lamp] = {{at: {5, 2, 2}, radius: 4, color: {1, 0.5, 0.2}}}
    tree := geometry({}, &g)?
    assert(incident(&tree, {5, 0, 2}, {0, 1, 0}, 0, &lamps) == vec3{})
    assert(incident(&tree, {2.7, 0, 2}, {0, 1, 0}, 0, &lamps).x > 0)
    switch caster(*g, &pts, {0, 1, 3}, {}) {
    case ok:
        assert(false)
    case fail:
        assert(g.positions.len == 3 && g.indices.len == 3)
    }
    return ok
}
