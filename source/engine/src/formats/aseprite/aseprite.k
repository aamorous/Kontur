package aseprite

import "std:json"
import "std:os"
import "assets"
import "std:math"
import "std:strings"
import "std:sort"
import "sprite"
import "shape"
import "viewport"

pub enum Direction {
    Forward
    Reverse
    Pingpong
    PingpongReverse
}

pub struct Frame {
    pub src: viewport.Rect
    pub trim, source: vec2
    pub duration: f32
}

pub struct Tag {
    pub name: string
    pub from, to: int
    pub direction: Direction
    pub repeat: int
}

pub struct Sheet {
    pub file_name, image_path: string
    pub image: sprite.Image
    pub frames: list[Frame]
    pub tags: list[Tag]
}

pub struct Player {
    pub sprite: sprite.Handle
    pub pivot: vec2
    pub speed: f32
    pub tag, frame, step, passes: int
    pub time: f64
    pub ended: bool
}

struct Rect {
    x, y, w, h: f32
}

struct Size {
    w, h: f32
}

struct JFrame {
    frame, spriteSourceSize: Rect
    sourceSize: Size
    duration: f32?
    rotated: bool
}

struct JTag {
    name: string
    from, to: int
    direction: string
    repeat: json.Raw
}

struct Meta {
    image: string
    frameTags: list[JTag]
}

struct Root {
    frames: json.Raw
    meta: Meta
}

file fun last_number(s: &string) -> int {
    end := s.len
    for end > 0 && (s[end - 1] < 48 || s[end - 1] > 57) {
        end -= 1
    }
    at := end
    for at > 0 && s[at - 1] >= 48 && s[at - 1] <= 57 {
        at -= 1
    }
    return strings.parse_int(s[at..end]) or 0
}

file fun frame_less(a, b: &string) -> bool {
    x, y := last_number(a), last_number(b)
    return x == y ? a < b : x < y
}

pub fun decode(text: &string, file_name: &string = "") -> Sheet or string {
    if text.len > 67108864 {
        return fail "aseprite: JSON больше 64 МиБ"
    }
    root: Root
    json.decode(text, *root)?
    frames: list[JFrame]
    if root.frames.text.len > 0 && root.frames.text[0] == 91 {
        json.decode(root.frames.text, *frames)?
    }
    else {
        values: map[string, JFrame]
        json.decode(root.frames.text, *values)?
        names: list[string]
        for name, _ in &values {
            names.push((name).clone())
        }
        sort.by(*names, frame_less)
        for name in &names {
            frames.push(values[name])
        }
    }
    if frames.len == 0 || frames.len > 1000000 {
        return fail "aseprite: нужно 1..1000000 кадров"
    }
    path := (root.meta.image).clone()
    slash := -1
    for i, b in &path {
        if b == 47 || b == 92 {
            slash = i
        }
    }
    sh: Sheet = {file_name: file_name.clone(), image_path: os.path_join(os.path_dir(file_name), path[slash + 1..])}
    for f in &frames {
        duration := f.duration or 100
        if f.rotated {
            return fail "aseprite: отключите rotation при экспорте атласа"
        }
        if !(f.frame.w >= 0 && f.frame.h >= 0 && f.frame.x >= 0 && f.frame.y >= 0 && duration >= 0 && duration < 1e12) {
            return fail "aseprite: неверный прямоугольник/длительность"
        }
        source := vec2{f.sourceSize.w, f.sourceSize.h}
        if source.x == 0 {
            source = {f.frame.w, f.frame.h}
        }
        sh.frames.push({src: {f.frame.x, f.frame.y, f.frame.w, f.frame.h}, trim: {f.spriteSourceSize.x, f.spriteSourceSize.y}, source: source, duration: duration / 1000})
    }
    for t in &root.meta.frameTags {
        direction: Direction
        switch t.direction {
        case "reverse":
            direction = Direction.Reverse
        case "pingpong":
            direction = Direction.Pingpong
        case "pingpong_reverse":
            direction = Direction.PingpongReverse
        case "", "forward":
        default:
            return fail "aseprite: неизвестное направление {t.direction}"
        }
        repeat := 0
        if t.repeat.text != "" {
            switch result_status in json.decode(t.repeat.text, *repeat) {
            case fail:

                value: string
                json.decode(t.repeat.text, *value)?
                repeat = strings.parse_int(&value)?

            case ok:
            }
        }
        sh.tags.push({name: t.name.clone(), from: math.clamp(t.from, 0, sh.frames.len - 1), to: math.clamp(t.to, math.clamp(t.from, 0, sh.frames.len - 1), sh.frames.len - 1), direction: direction, repeat: math.max(repeat, 0)})
    }
    return ok sh
}

pub fun load(store: *sprite.Store, path: &string) -> Sheet or string {
    data := assets.read(path)?
    sh := decode(&data, path)?
    sh.image = sprite.load(*store, sh.image_path)?
    return ok sh
}

pub fun create(store: *sprite.Store, sh: &Sheet, x: f32 = 0, y: f32 = 0, z: int = 0) -> Player or string {
    if sh.frames.len == 0 {
        return fail "aseprite.create: пустой sheet"
    }
    h := sprite.create(*store, sh.image, x, y)?
    store.items[h].z = z
    p: Player = {sprite: h, pivot: {0.5, 0.5}, speed: 1, tag: -1, step: 1}
    show(*p, sh, *store)
    return ok p
}

pub fun play(p: *Player, sh: &Sheet, name: &string = "", restart: bool = false) -> void or string {
    tag := -1
    if name != "" {
        for i, t in &sh.tags {
            if t.name == name {
                tag = i
            }
        }
        if tag < 0 {
            return fail "aseprite: нет тега {name}"
        }
    }
    if tag == p.tag && !restart && !p.ended {
        return ok
    }
    p.tag = tag
    p.time = 0
    p.passes = 0
    p.ended = false
    p.step = 1
    p.frame = 0
    if tag >= 0 {
        t := (sh.tags[tag]).clone()
        back := t.direction == Direction.Reverse || t.direction == Direction.PingpongReverse
        p.frame = back ? t.to : t.from
        p.step = back ? -1 : 1
    }
    return ok
}

file fun next(p: *Player, sh: &Sheet) {
    if p.tag < 0 {
        p.frame = (p.frame + 1) % sh.frames.len
        return
    }
    t := (sh.tags[p.tag]).clone()
    frame := p.frame + p.step
    if frame < t.from || frame > t.to {
        p.passes += 1
        if t.repeat > 0 && p.passes >= t.repeat {
            p.ended = true
            return
        }
        switch t.direction {
        case Direction.Pingpong, Direction.PingpongReverse:
            p.step = -p.step
            frame = t.from == t.to ? t.from : p.frame + p.step
        case Direction.Forward:
            frame = t.from
        case Direction.Reverse:
            frame = t.to
        }
    }
    p.frame = frame
}

pub fun update(p: *Player, sh: &Sheet, store: *sprite.Store, dt: f32) -> void or string {
    if sh.frames.len == 0 || p.frame < 0 || p.frame >= sh.frames.len || p.tag >= sh.tags.len {
        return fail "aseprite.update: player не соответствует sheet"
    }
    if !(dt >= 0 && dt < 1e9 && p.speed >= 0 && p.speed < 1e9) {
        return fail "aseprite.update: неверный dt/speed"
    }
    p.time += f64(dt) * f64(p.speed)
    for guard in 0..1000 {
        if p.ended {
            break
        }
        duration := f64(sh.frames[p.frame].duration)
        if duration <= 0 || p.time < duration {
            break
        }
        p.time -= duration
        next(*p, sh)
    }
    show(*p, sh, *store)
    return ok
}

pub fun show(p: *Player, sh: &Sheet, store: *sprite.Store) {
    if !store.items.has(p.sprite) || sh.frames.len == 0 {
        return
    }
    f := sh.frames[math.clamp(p.frame, 0, sh.frames.len - 1)]
    sprite.anim_stop(*store, p.sprite)
    store.items[p.sprite].image = sh.image
    store.items[p.sprite].src = f.src
    store.items[p.sprite].w = f.src.w
    store.items[p.sprite].h = f.src.h
    store.items[p.sprite].pivot_x = f.src.w > 0 ? (p.pivot.x * f.source.x - f.trim.x) / f.src.w : f32(0.5)
    store.items[p.sprite].pivot_y = f.src.h > 0 ? (p.pivot.y * f.source.y - f.trim.y) / f.src.h : f32(0.5)
}

pub fun done(p: &Player) -> bool {
    return p.ended
}

pub fun playing(p: &Player, sh: &Sheet) -> string {
    return p.tag >= 0 && p.tag < sh.tags.len ? (sh.tags[p.tag].name).clone() : ""
}

pub fun frame_in_tag(p: &Player, sh: &Sheet) -> int {
    return p.tag >= 0 && p.tag < sh.tags.len ? p.frame - sh.tags[p.tag].from : p.frame
}

pub fun tag_frames(sh: &Sheet, name: &string) -> int, int, bool {
    for t in &sh.tags {
        if t.name == name {
            return t.from, t.to, true
        }
    }
    return 0, 0, false
}

pub fun draw(c: *shape.Canvas, sh: &Sheet, frame: int, x, y: f32, pivot: &vec2 = {0.5, 0.5}, scale: f32 = 1, color: &vec4 = {1, 1, 1, 1}) {
    if sh.frames.len == 0 {
        return
    }
    f := sh.frames[math.clamp(frame, 0, sh.frames.len - 1)]
    sprite.draw_part(*c, sh.image, {x + (f.trim.x - pivot.x * f.source.x) * scale, y + (f.trim.y - pivot.y * f.source.y) * scale, f.src.w * scale, f.src.h * scale}, f.src, color)
}
