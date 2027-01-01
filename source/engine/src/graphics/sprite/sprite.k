package sprite

import "std:math"
import "engine:internal/render"
import "font"
import "shape"
import "viewport"

pub struct Slice9 {
    pub borders: vec4
    pub scale: f32
    pub tile: bool
}

pub struct Image {
    pub texture: render.Texture
    pub size: vec2
    pub slice: Slice9?
}

pub struct Sprite {
    pub x, y, w, h: f32
    pub scale, rotation, pivot_x, pivot_y: f32
    pub color: vec4
    pub z: int
    pub owner: u32
    text: i32
    pub visible, flip_x, flip_y: bool
    pub image: Image
    pub blend: render.Blend
    pub effect: render.Effect
    pub src: viewport.Rect
    animation: Anim
    frame: int
    started: f64
    phase: f64
    rate: f32
    parent, child, previous, next: Handle
    cached: World
    stamp: int
}

pub distinct Handle: handle[Sprite]

pub struct Store {
    pub items: pool[Sprite]
    order: list[Handle]
    scratch, sorted: list[i32]
    layers: list[u64]
    // Holds new handles beyond a full order list between draws. Once compacted
    // the same storage is empty and can serve as the parent stack during draw.
    extra: list[Handle]
    stamp: int
    capacity: int
    sorting_on: bool
    now: f64
    images: map[string, Image]
    texts: list[TextData]
    first_free_text: i32
    active_texts: int
}

pub struct World {
    pub position: vec2
    pub scale, rotation: f32
    pub visible: bool
}

// Reserve the pool and sorting workspace at loading time. Full stores return
// an error rather than growing during a frame or giving out a shared dummy.
pub fun open(capacity: int = 4096) -> Store or string {
    if capacity < 1 || capacity > 1000000 {
        return fail "sprite.open: вместимость от 1 до 1000000"
    }
    s: Store = {capacity: capacity, sorting_on: true}
    s.order.reserve(capacity)
    s.scratch.reserve(capacity)
    s.sorted.reserve(capacity)
    s.layers.reserve(capacity)
    s.extra.reserve(capacity)
    for i in 0..capacity {
        s.sorted.push(0)
    }
    for i in 0..capacity {
        s.order.push(Handle(s.items.add({})))
    }
    for h in &s.order {
        s.items.remove(h)
    }
    s.order.clear()
    return ok s
}

fun compact(s: *Store) {
    n := 0
    for i in 0..s.order.len {
        h := s.order[i]
        if s.items.has(h) {
            if n != i {
                s.order[n] = h
            }
            n += 1
        }
    }
    for s.order.len > n {
        s.order.pop()
    }
    for h in &s.extra {
        if s.items.has(h) {
            s.order.push(h)
        }
    }
    s.extra.clear()
}

pub fun create(s: *Store, picture: &Image, x: f32 = 0, y: f32 = 0) -> Handle or string {
    if s.items.len >= s.capacity {
        return fail "sprite.create: пул заполнен"
    }
    // Even at maximum occupancy, alternating destroy/create pays for at
    // most one sweep per capacity replacements, not one per handle.
    if s.extra.len == s.capacity {
        compact(*s)
    }
    h := s.items.add({image: picture, x: x, y: y, w: picture.size.x, h: picture.size.y,
        scale: 1, pivot_x: 0.5, pivot_y: 0.5, visible: true, color: {1, 1, 1, 1}})
    if s.order.len < s.capacity {
        s.order.push(Handle(h))
    } else {
        s.extra.push(Handle(h))
    }
    return ok Handle(h)
}

pub fun count(s: &Store) -> int {
    return s.items.len
}

pub fun alive(s: &Store, h: &Handle) -> bool {
    return s.items.has(h)
}

pub fun set_sorting(s: *Store, enabled: bool) {
    s.sorting_on = enabled
}

pub fun sorting(s: &Store) -> bool {
    return s.sorting_on
}

pub fun set_image(s: *Store, h: &Handle, picture: &Image) -> void or string {
    key := h
    if !s.items.has(key) {
        return fail "sprite.set_image: устаревшая ручка"
    }
    if s.items[key].text > 0 {
        release_text(*s, s.items[key].text - 1)
        s.items[key].text = 0
    }
    s.items[key].image = picture
    s.items[key].w = picture.size.x
    s.items[key].h = picture.size.y
    s.items[key].animation = {}
    s.items[key].frame = 0
    s.items[key].src = {}
    return ok
}

file fun unlink(s: *Store, h: &Handle) {
    p, prev, next := s.items[h].parent, s.items[h].previous, s.items[h].next
    if s.items.has(prev) {
        s.items[prev].next = next
    }
    else if s.items.has(p) {
        s.items[p].child = next
    }
    if s.items.has(next) {
        s.items[next].previous = prev
    }
    s.items[h].parent = {}
    s.items[h].previous = {}
    s.items[h].next = {}
}

// Parenting retains the local offset, just as the original engine did.
pub fun set_parent(s: *Store, h: &Handle, parent: &Handle) -> void or string {
    key, p := h, parent
    if !s.items.has(key) {
        return fail "sprite.set_parent: устаревшая ручка"
    }
    if p != {} && !s.items.has(p) {
        return fail "sprite.set_parent: родитель не существует"
    }
    at := p
    for s.items.has(at) {
        if at == key {
            return fail "sprite.set_parent: цикл родителей"
        }
        at = s.items[at].parent
    }
    unlink(*s, key)
    if s.items.has(p) {
        first := s.items[p].child
        s.items[key].parent = p
        s.items[key].next = first
        if s.items.has(first) {
            s.items[first].previous = key
        }
        s.items[p].child = key
    }
    return ok
}

// Empty for a root or stale handle. Only immediate live children are counted.
pub fun parent(s: &Store, h: &Handle) -> Handle {
    if !s.items.has(h) {
        return {}
    }
    p := s.items[h].parent
    return s.items.has(p) ? p : Handle{}
}

pub fun child_count(s: &Store, h: &Handle) -> int {
    if !s.items.has(h) {
        return 0
    }
    n := 0
    child := s.items[h].child
    for s.items.has(child) && n < s.items.len {
        n += 1
        child = s.items[child].next
    }
    return n
}

// Iterative postorder: no recursive stack, no allocations, each child once.
pub fun destroy(s: *Store, h: &Handle) -> bool {
    root := h
    if !s.items.has(root) {
        return false
    }
    at := root
    for {
        child := s.items[at].child
        if s.items.has(child) {
            at = child
            continue
        }
        parent := s.items[at].parent
        done := at == root
        if s.items[at].text > 0 {
            release_text(*s, s.items[at].text - 1)
        }
        unlink(*s, at)
        s.items.remove(at)
        if done {
            break
        }
        at = parent
    }
    return true
}

file fun turn(p: &vec2, degrees: f32) -> vec2 {
    if degrees == 0 {
        return p
    }
    a := degrees * 0.017453292519943295
    co, si := math.cos(a), math.sin(a)
    return {
        p.x * co - p.y * si, p.x * si + p.y * co
    }
}

file fun local_world(v: &Sprite) -> World {
    return {position: {v.x, v.y}, scale: v.scale, rotation: v.rotation, visible: v.visible}
}

pub fun world(s: &Store, h: &Handle) -> World? {
    at := h
    if !s.items.has(at) {
        return none
    }
    w := local_world(s.items[at])
    at = s.items[at].parent
    for s.items.has(at) {
        p := &s.items[at]
        w.position = vec2{p.x, p.y} + turn(w.position * p.scale, p.rotation)
        w.scale *= p.scale
        w.rotation += p.rotation
        w.visible = w.visible && p.visible
        at = p.parent
    }
    return w
}

pub fun world_pos(s: &Store, h: &Handle) -> vec2 {
    w := world(s, h) or return {}
    return w.position
}

pub fun world_scale(s: &Store, h: &Handle) -> f32 {
    w := world(s, h) or return 0
    return w.scale
}

pub fun world_rotation(s: &Store, h: &Handle) -> f32 {
    w := world(s, h) or return 0
    return w.rotation
}

// Public fields can change in update, so caches live for one draw only.
// Resolve each ancestor once, even if the children have different z layers.
@inline file fun cached_or_root(v: *Sprite, stamp: int) -> World? {
    if v.stamp == stamp {
        return v.cached
    }
    if v.parent != {} {
        return none
    }
    root := local_world(v)
    if v.child != {} {
        v.cached = root
        v.stamp = stamp
    }
    return root
}

file fun prepared_world(s: *Store, h: &Handle) -> World {
    if ready := cached_or_root(*s.items[h], s.stamp) {
        return ready
    }
    at := h
    for s.items.has(at) && s.items[at].stamp != s.stamp {
        s.extra.push(at)
        at = s.items[at].parent
    }
    w: World = {scale: 1, visible: true}
    if s.items.has(at) {
        w = s.items[at].cached
    }
    for s.extra.len > 0 {
        key := s.extra[s.extra.len - 1]
        s.extra.pop()
        v := &s.items[key]
        w.position += turn(vec2{v.x, v.y} * w.scale, w.rotation)
        w.rotation += v.rotation
        w.scale *= v.scale
        w.visible = w.visible && v.visible
        s.items[key].cached = w
        s.items[key].stamp = s.stamp
    }
    return w
}

pub fun pivot(v: &Sprite) -> vec2 {
    return {v.flip_x ? 1 - v.pivot_x : v.pivot_x, v.flip_y ? 1 - v.pivot_y : v.pivot_y}
}

// Use an already resolved transform for collision and picking queries.
pub fun world_rect(v: &Sprite, w: &World) -> viewport.Rect {
    p := pivot(v)
    return {
        w.position.x - v.w * w.scale * p.x, w.position.y - v.h * w.scale * p.y, v.w * w.scale, v.h * w.scale
    }
}

pub fun rect(s: &Store, h: &Handle) -> viewport.Rect {
    w := world(s, h) or return {}
    return world_rect(s.items[h], w)
}

pub fun contains(s: &Store, h: &Handle, point: &vec2) -> bool {
    w := world(s, h) or return false
    p := turn(point - w.position, -w.rotation) + w.position
    r := world_rect(s.items[h], w)
    return r.w != 0 && r.h != 0 && p.x >= math.min(r.x, r.x + r.w) && p.y >= math.min(r.y, r.y + r.h) && p.x < math.max(r.x, r.x + r.w) && p.y < math.max(r.y, r.y + r.h)
}

// Stable signed-z radix sort. Equal layers retain creation order, including
// after a pool slot is recycled. Transparency must never be texture-sorted.
file fun layer_key(z: int) -> u64 {
    if z < 0 {
        return u64(z - (-9223372036854775807 - 1))
    }
    return u64(z) | (u64(1) << 63)
}

// An empty permutation means creation order. When a permutation is needed,
// sort compact indices and read each sprite's z only once into a dense array.
file fun ordered(s: *Store) {
    compact(*s)
    s.scratch.clear()
    n := s.order.len
    if n < 2 {
        return
    }
    if s.active_texts == 0 || s.active_texts == n {
        if !s.sorting_on {
            return
        }
        previous := s.items[s.order[0]].z
        i := 1
        for i < n {
            z := s.items[s.order[i]].z
            if z < previous {
                break
            }
            previous = z
            i += 1
        }
        if i == n {
            return
        }
        for index in 0..n {
            s.scratch.push(i32(index))
        }
    } else {
        // Text follows images at the same depth, even with sorting off.
        for i, h in &s.order {
            if s.items[h].text == 0 {
                s.scratch.push(i32(i))
            }
        }
        for i, h in &s.order {
            if s.items[h].text > 0 {
                s.scratch.push(i32(i))
            }
        }
        if !s.sorting_on {
            return
        }
    }
    // Offset unsigned keys by their minimum. A small range straddling zero
    // then needs one byte, even at the limits of the signed integer type.
    s.layers.clear()
    lo, hi := layer_key(s.items[s.order[0]].z), u64(0)
    for h in &s.order {
        key := layer_key(s.items[h].z)
        s.layers.push(key)
        lo, hi = math.min(lo, key), math.max(hi, key)
    }
    span := hi - lo
    bits := 0
    for span > 0 {
        if bits % 16 == 0 {
            distribute(s.layers, s.scratch, *s.sorted, lo, bits)
        } else {
            distribute(s.layers, s.sorted[..n], *s.scratch, lo, bits)
        }
        bits += 8
        span >>= 8
    }
    if bits % 16 != 0 {
        for i in 0..n {
            s.scratch[i] = s.sorted[i]
        }
    }
}

file fun distribute(layers: &list[u64], src: &list[i32], dst: *list[i32], base: u64, bits: int) {
    counts: int[256]
    for index in &src {
        key := layers[index] - base
        counts[int((key >> bits) & 255)] += 1
    }
    offset := 0
    for i in 0..256 {
        n := counts[i]
        counts[i] = offset
        offset += n
    }
    for index in &src {
        key := layers[index] - base
        bucket := int((key >> bits) & 255)
        dst[counts[bucket]] = index
        counts[bucket] += 1
    }
}

file fun draw_sprite(s: &Store, c: *shape.Canvas, v: &Sprite, w: &World) {
    if !w.visible || w.scale == 0 || !(math.abs(w.position.x) < 1e30 && math.abs(w.position.y) < 1e30 && math.abs(w.scale) < 1e10 && math.abs(w.rotation) < 1e30) {
        return
    }
    if v.text > 0 {
        draw_text(s, *c, v, w)
        return
    }
    if !(v.w > 0 && v.w < 1e20 && v.h > 0 && v.h < 1e20 && v.image.size.x > 0 && v.image.size.x < 1e20 && v.image.size.y > 0 && v.image.size.y < 1e20 && v.color.w > 0) {
        return
    }
    uv := source_rect(v, s.now)
    if v.flip_x {
        uv.x += uv.w
        uv.w = -uv.w
    }
    if v.flip_y {
        uv.y += uv.h
        uv.h = -uv.h
    }
    p := pivot(v)
    area := viewport.Rect{-v.w * p.x, -v.h * p.y, v.w, v.h}
    if v.effect.kind == render.EffectKind.None && v.image.slice == none {
        shape.blend(*c, v.blend)
        shape.image_transformed(*c, v.image.texture, area, uv, v.color, w.position, w.rotation * 0.017453292519943295, w.scale)
        return
    }
    shape.save(*c)
    shape.translate(*c, w.position)
    shape.rotate(*c, w.rotation * 0.017453292519943295)
    shape.scale(*c, {w.scale, w.scale})
    shape.blend(*c, v.blend)
    if v.effect.kind != render.EffectKind.None {
        switch result_status in shape.effect_data(*c, effect_value(s, v.effect)) {
        case fail:

            _ = shape.restore(*c)
            return

        case ok:
        }
    }
    draw_region(*c, v.image, area, uv, v.color, v.flip_x, v.flip_y)
    switch failure in shape.restore(*c) {
    case fail:

        panic("sprite transform stack")

    case ok:
    }
}

pub fun draw(s: *Store, c: *shape.Canvas) {
    ordered(*s)
    if s.stamp == 9223372036854775807 {
        for _, v in *s.items {
            v.stamp = 0
        }
        s.stamp = 0
    }
    s.stamp += 1
    shape.save(*c)
    for i in 0..s.order.len {
        h := s.order[s.scratch.len == 0 ? i : int(s.scratch[i])]
        w := prepared_world(*s, h)
        draw_sprite(s, *c, s.items[h], w)
    }
    switch failure in shape.restore(*c) {
    case fail:

        panic("sprite transform stack")

    case ok:
    }
}
