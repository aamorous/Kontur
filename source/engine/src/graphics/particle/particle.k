// Prepared CPU particles, texture handles and generational emitter handles.
// State belongs to a scene/script; no hidden global owner or frame allocation.
package particle

import "std:math"
import "std:rand"
import "sprite"
import "engine:internal/render"
import "shape"

pub enum Shape {
    Point
    Circle
    Ring
    Line
    Rect
}

pub struct Fx {
    pub image: sprite.Image
    pub life, life_var, speed, speed_var, angle, spread, gravity, drag: f32
    pub size, size_end: f32
    pub color, color_end: vec4
    pub jitter, rotation, rotation_var, spin, spin_var: f32
    pub face_motion: bool
    pub blend: render.Blend
    pub shape: Shape
    pub shape_w, shape_h, shape_turn: f32
}

pub struct Emitter {
    pub x, y, rate: f32
    pub active: bool
    pub parent: sprite.Handle
    pub fx: Fx
    pub owner: u32
    carry: f32
}

pub distinct Handle: handle[Emitter]

struct Particle {
    position, velocity: vec2
    age, life, gravity, drag, size0, size1, rotation, spin: f32
    color0, color1: vec4
    texture: render.Texture
    owner: u32
    face_motion: bool
    blend: render.Blend
}

pub struct Store {
    pub emitters: pool[Emitter]
    particles: list[Particle]
    rng: rand.Rand?
    capacity, emitter_capacity: int
    blend_mask: u32
}

@drop
file fun release(store: *Store) {
    store.emitters = {}
    store.particles = {}
}

pub fun fx(image: &sprite.Image = {}) -> Fx {
    return {
        image: image, life: 0.8, life_var: 0.3, speed: 150, speed_var: 60, angle: -90, spread: 360,
        size: 8, color: {1, 1, 1, 1}, color_end: {1, 1, 1, 0}
    }
}

pub fun open(particles: int = 4096, emitters: int = 64, seed: u64 = 1) -> Store or string {
    if particles < 1 || particles > 1000000 || emitters < 1 || emitters > 65536 {
        return fail "particle.open: неверная вместимость"
    }
    store: Store = {capacity: particles, emitter_capacity: emitters, rng: rand.make(seed)}
    store.particles.reserve(particles)
    // Grow the pool only here, including its free-slot metadata.
    ids: list[Handle]
    ids.reserve(emitters)
    for i in 0..emitters {
        ids.push(Handle(store.emitters.add({})))
    }
    for id in &ids {
        store.emitters.remove(id)
    }
    return ok store
}

file fun finite(value: f32) -> bool {
    return value >= -1e30 && value <= 1e30
}

file fun valid(f: &Fx) -> bool {
    return finite(f.life) && finite(f.life_var) && finite(f.speed) && finite(f.speed_var) && finite(f.angle) && finite(f.spread) &&
    finite(f.gravity) && finite(f.drag) && finite(f.size) && finite(f.size_end) && finite(f.jitter) && finite(f.rotation) &&
    finite(f.rotation_var) && finite(f.spin) && finite(f.spin_var) && finite(f.shape_w) && finite(f.shape_h) && finite(f.shape_turn) &&
    finite(f.color.x) && finite(f.color.y) && finite(f.color.z) && finite(f.color.w) &&
    finite(f.color_end.x) && finite(f.color_end.y) && finite(f.color_end.z) && finite(f.color_end.w)
}

file fun random(rng: *rand.Rand, lo, hi: f32) -> f32 {
    return f32(rand.float_range(*rng, f64(lo), f64(hi)))
}

file fun turn(point: &vec2, degrees: f32) -> vec2 {
    angle := degrees * 0.017453292519943295
    co := math.cos(angle)
    si := math.sin(angle)
    return {
        point.x * co - point.y * si, point.x * si + point.y * co
    }
}

file fun spawn(particles: *list[Particle], rng: *rand.Rand, f: &Fx, position: &vec2, owner: u32) {
    angle := (f.angle + random(*rng, -f.spread / 2, f.spread / 2)) * 0.017453292519943295
    speed := f.speed + random(*rng, -f.speed_var, f.speed_var)
    radius := f.jitter > 0 ? random(*rng, 0, f.jitter) : f32(0)
    radial := random(*rng, 0, 6.283185307179586)
    // Advance the same random stream even for exact, unjittered bursts.
    at := position
    if radius != 0 {
        at += vec2{radius * math.cos(radial), radius * math.sin(radial)}
    }
    if f.shape == Shape.Circle || f.shape == Shape.Ring {
        distance := f.shape == Shape.Ring ? f.shape_w : f.shape_w * math.sqrt(random(*rng, 0, 1))
        direction := random(*rng, 0, 6.283185307179586)
        at += vec2{distance * math.cos(direction), distance * math.sin(direction)}
    } else if f.shape == Shape.Line {
        at += turn({random(*rng, -f.shape_w / 2, f.shape_w / 2), 0}, f.shape_turn)
    } else if f.shape == Shape.Rect {
        at += vec2{random(*rng, -f.shape_w / 2, f.shape_w / 2), random(*rng, -f.shape_h / 2, f.shape_h / 2)}
    }
    particles.push({position: at, velocity: {speed * math.cos(angle), speed * math.sin(angle)},
        life: math.max(f.life + random(*rng, -f.life_var, f.life_var), f32(0.05)), gravity: f.gravity, drag: f.drag,
        size0: f.size, size1: f.size_end, rotation: f.rotation + (f.rotation_var != 0 ? random(*rng, -f.rotation_var, f.rotation_var) : f32(0)),
        spin: f.spin + (f.spin_var != 0 ? random(*rng, -f.spin_var, f.spin_var) : f32(0)),
        color0: f.color, color1: f.color_end, texture: f.image.texture, owner: owner, face_motion: f.face_motion, blend: f.blend})
}

pub fun burst(store: *Store, f: &Fx, x, y: f32, count: int, owner: u32 = 0) -> int {
    if !valid(f) || !finite(x) || !finite(y) || count <= 0 {
        return 0
    }
    amount := math.min(count, store.capacity - store.particles.len)
    if amount <= 0 {
        return amount
    }
    rng := store.rng.take() or return 0
    store.blend_mask |= u32(1) << int(f.blend)
    for i in 0..amount {
        spawn(*store.particles, *rng, f, {x, y}, owner)
    }
    store.rng = rng
    return amount
}

pub fun emitter(store: *Store, f: &Fx, x, y, rate: f32, owner: u32 = 0, parent: &sprite.Handle = {}) -> Handle or string {
    if !valid(f) || !finite(x) || !finite(y) || !(rate >= 0 && rate <= 1e9) {
        return fail "particle.emitter: неверные параметры"
    }
    if store.emitters.len == store.emitter_capacity {
        return fail "particle.emitter: пул заполнен"
    }
    return ok Handle(store.emitters.add({fx: f, x: x, y: y, rate: rate, active: true, owner: owner, parent: parent}))
}

pub fun destroy(store: *Store, handle: &Handle) -> bool {
    return store.emitters.remove(handle) != none
}

pub fun count(store: &Store) -> int {
    return store.particles.len
}

pub fun clear(store: *Store) {
    store.particles.clear()
    store.emitters.clear()
    store.blend_mask = 0
}

pub fun destroy_owner(store: *Store, owner: u32) -> int {
    for handle, value in &store.emitters {
        if value.owner == owner {
            store.emitters.remove(handle)
        }
    }
    removed := 0
    i := 0
    for i < store.particles.len {
        if store.particles[i].owner == owner {
            store.particles.swap_remove(i)
            removed += 1
        } else {
            i += 1
        }
    }
    return removed
}

pub fun update(store: *Store, dt: f32, parents: &sprite.Store = sprite.empty_store()) {
    if !(dt >= 0 && dt <= 60) {
        return
    }
    rng := store.rng.take()?
    for _, e in *store.emitters {
        if !valid(e.fx) || !finite(e.x) || !finite(e.y) || !(e.rate > 0 && e.rate <= 1e9) || !e.active {
            e.carry = 0
            continue
        }
        at := vec2{e.x, e.y}
        if e.parent != (sprite.Handle{}) {
            if parent := sprite.world(parents, e.parent) {
                at = parent.position + turn(at * parent.scale, parent.rotation)
            } else {
                e.parent = {}
                e.active = false
                e.carry = 0
                continue
            }
        }
        if !finite(at.x) || !finite(at.y) {
            e.carry = 0
            continue
        }
        e.carry += e.rate * dt
        whole := int(e.carry)
        e.carry -= f32(whole)
        // A full store discards births without touching RNG. Never spin over
        // millions of no-op spawns after a slow frame or a very high rate.
        amount := math.min(whole, store.capacity - store.particles.len)
        for i in 0..amount {
            spawn(*store.particles, *rng, e.fx, at, e.owner)
        }
    }
    store.blend_mask = 0
    i := 0
    for i < store.particles.len {
        if advance(*store.particles[i], dt) {
            store.blend_mask |= u32(1) << int(store.particles[i].blend)
            i += 1
        } else {
            // The last particle has not been updated yet. Visit it at i.
            store.particles.swap_remove(i)
        }
    }
    store.rng = rng
}

@inline file fun advance(p: *Particle, dt: f32) -> bool {
    p.age += dt
    if p.age >= p.life {
        return false
    }
    slow := p.drag > 0 ? 1 / (1 + p.drag * dt) : f32(1)
    p.velocity.x *= slow
    p.velocity.y = p.velocity.y * slow + p.gravity * dt
    p.position += p.velocity * dt
    p.rotation += p.spin * dt
    return true
}

pub struct Sample {
    pub position, velocity: vec2
    pub age, life, size, rotation: f32
    pub color: vec4
    pub texture: render.Texture
    pub blend: render.Blend
    pub owner: u32
}

pub fun sample(store: &Store, index: int) -> Sample? {
    if index < 0 || index >= store.particles.len {
        return none
    }
    return interpolate(store.particles[index])
}

@inline file fun interpolate(p: &Particle) -> Sample {
    t := p.age / p.life
    return {
        position: p.position, velocity: p.velocity, age: p.age, life: p.life,
        size: p.size0 + (p.size1 - p.size0) * t, rotation: p.face_motion ? math.atan2(p.velocity.y, p.velocity.x) * 57.29577951308232 : p.rotation,
        color: p.color0 + (p.color1 - p.color0) * t, texture: p.texture, blend: p.blend, owner: p.owner
    }
}

pub fun draw(store: &Store, canvas: *shape.Canvas) {
    if store.particles.len == 0 {
        return
    }
    shape.save(*canvas)
    modes: render.Blend[4] = {render.Blend.Alpha, render.Blend.Add, render.Blend.Multiply, render.Blend.Light}
    for mode in &modes {
        if (store.blend_mask & (u32(1) << int(mode))) == 0 {
            continue
        }
        shape.blend(*canvas, mode)
        for i in 0..store.particles.len {
            if store.particles[i].blend != mode {
                continue
            }
            p := interpolate(store.particles[i])
            if p.size <= 0 || p.color.w <= 0 {
                continue
            }
            shape.image_transformed(*canvas, p.texture, {-p.size / 2, -p.size / 2, p.size, p.size}, {0, 0, 1, 1}, p.color, p.position, p.rotation * 0.017453292519943295)
        }
    }
    switch failure in shape.restore(*canvas) {
    case fail:

        panic("particle transform stack")

    case ok:
    }
}
