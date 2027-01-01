// Storage records stay in original index order. Only the instance count
// may change. The bounds are in object space, the six planes are transformed
// once per object. The half-size has w = 0 and the centre has w = 1.
@shader
struct Region {
    center: vec4
    extent: vec4
    draw: uvec4
    tail: uvec4
}

struct Clip {
    plane: vec4[6]
    reach: vec4[6]
}

fun support(box: Region, p, r: vec4) -> f32 {
    q := box.center * p + box.extent * r
    return (q.x + q.y) + (q.z + q.w)
}

@compute
fun visible(box: Region, clip: uniform Clip) -> Region {
    a := support(box, clip.plane[0], clip.reach[0])
    b := support(box, clip.plane[1], clip.reach[1])
    c := support(box, clip.plane[2], clip.reach[2])
    d := support(box, clip.plane[3], clip.reach[3])
    e := support(box, clip.plane[4], clip.reach[4])
    f := support(box, clip.plane[5], clip.reach[5])
    near := min(min(a, b), min(c, d))
    result := box
    result.draw.y = min(near, min(e, f)) < -0.0001 ? u32(0) : u32(1)
    return result
}
