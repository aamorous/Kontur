// Main-thread texture residency. All disk, HTTP, decode and upload work is
// delegated to loader. The streaming policy never waits for a request.
package texstream

import "std:math"
import "loader"
import "lifecycle"
import "engine:internal/render"
import "services"
import "texmip"

when build.os == "android" {
    import "std:thread"
}

pub struct Texture {
    slot: int
    generation: u64
}

pub struct Level {
    pub path: string
    pub width, height: int
}

pub struct Info {
    // Zero-based indices into the source levels. -1 means absent.
    pub current, wanted, target, loading: int
    pub width, height, resident, reserved, uploaded, idle: int
    pub visible, limited, failed, prefetched: bool
}

pub struct Stats {
    pub budget, resident, reserved, peak: int
    pub limit, pressure_remaining: int
    pub textures, active, visible, limited, loading, prefetching: int
    pub requests, completed, cancellations, evictions, failures: int
    // Totals over completed requests. Canceled or failed uploads are excluded.
    pub uploaded_bytes, upload_calls, upload_ns, max_upload_ns: i64
}

struct Source {
    path: string
    width, height, edge, bytes, resize: int
}

struct Ticket {
    request: loader.Request
    texture: render.Texture
    level, bytes: int
}

struct Entry {
    generation: u64
    levels: list[Source]
    linear, mipmaps, active: bool
    base, detail, pending: Ticket
    pixels: f32
    next_priority, priority, idle, shrinking, ahead: int
    wanted, target, ceiling: int
    failure: string
}

struct Rank {
    index, idle, priority, edge: int
}

struct Core {
    source: loader.Service
    registration: services.Registration
    entries: list[Entry]
    free: list[int]
    order, scratch: list[Rank]
    capacity, workers, decoded_limit, idle_frames, down_frames, frame: int
    pressure_frames: int
    warnings: u64
    when build.os == "android" {
        monitoring, checking: bool
        pressure_requests, pressure_results: chan[bool]
        pressure_worker: thread[void]
    }
    stats: Stats
    dirty, closed: bool
}

pub struct Service {
    core: list[Core]
}

file serial: u64

pub fun empty_service() -> Service {
    return {}
}

// The budget covers resident RGBA8 plus reservations for complete replacements,
// including mip tails. The decode limit applies per level, including its tail.
pub fun open(budget: int? = none, capacity: int = 256, workers: int = 2, idle_frames: int = 120,
    down_frames: int = 8, encoded_limit: int = 83886080, decoded_limit: int = 100663296, pressure_frames: int = 600) -> Service or string {
    limit := budget or services.texture_limit()
    if limit < 0 || limit > 2147483647 || capacity < 1 || capacity > 16384 || workers < 1 || workers > 32 ||
    idle_frames < 1 || down_frames < 1 || pressure_frames < 0 || decoded_limit < 4 || decoded_limit > 2147483647 {
        return fail "texstream.open: invalid limits"
    }
    s: Service
    s.core.push({source: loader.empty_service(), registration: services.empty_registration(), capacity: capacity,
        workers: workers, decoded_limit: decoded_limit, idle_frames: idle_frames, down_frames: down_frames,
        warnings: lifecycle.memory_warnings(), pressure_frames: pressure_frames, stats: {limit: limit, budget: limit}})
    s.core[0].source = loader.open(capacity: 2 * capacity + workers, workers: workers, encoded_limit: encoded_limit,
        decoded_limit: decoded_limit, resident_limit: 2147483647)?
    s.core[0].order.reserve(capacity)
    s.core[0].scratch.reserve(capacity / 2)
    unsafe {
        s.core[0].registration = services.register(addr(s.core[0]), {pump: pump_hook, pending: pending_hook, close: close_hook})?
    }
    return ok s
}

@drop
file fun drop_service(s: *Service) {
    close(*s)
}

fun live(s: &Service) -> bool {
    return s.core.len != 0 && !s.core[0].closed
}

fun valid(s: &Service, id: &Texture) -> bool {
    return live(s) && id.generation != 0 && id.slot >= 0 && id.slot < s.core[0].entries.len &&
    s.core[0].entries[id.slot].generation == id.generation
}

// Coarsest to finest. A level may skip intermediate resolutions. All sources
// are independent files or URLs, so the original is never needed at distance.
pub fun add(s: *Service, levels: &list[Level], linear: bool = true, mipmaps: bool = true) -> Texture or string {
    return insert(*s, levels, linear, mipmaps, false)
}

file fun insert(s: *Service, levels: &list[Level], linear, mipmaps, resize: bool) -> Texture or string {
    if !live(s) || s.core[0].stats.textures == s.core[0].capacity {
        return fail "texstream.add: closed or full service"
    }
    if levels.len < 1 || levels.len > 15 {
        return fail "texstream.add: expected 1 to 15 levels"
    }
    entry: Entry = {linear: linear, mipmaps: mipmaps, wanted: -1, target: -1, ceiling: levels.len - 1}
    for index, level in &levels {
        bytes := texmip.byte_count(level.width, level.height, mipmaps)
        if bytes == 0 || level.path.len < 1 || level.path.len > 8192 {
            return fail "texstream.add: invalid path or dimensions"
        }
        for byte in &level.path {
            if byte == 0 {
                return fail "texstream.add: NUL in path"
            }
        }
        if index > 0 && !resize {
            prev := &levels[index - 1]
            w, h := level.width, level.height
            for w > prev.width || h > prev.height {
                w = math.max(w / 2, 1)
                h = math.max(h / 2, 1)
            }
            if w != prev.width || h != prev.height || (w == level.width && h == level.height) {
                return fail "texstream.add: levels must be ordered mip sizes, smallest first"
            }
        }
        edge := math.max(level.width, level.height)
        entry.levels.push({path: level.path.clone(), width: level.width, height: level.height,
            edge: edge, bytes: bytes, resize: resize && index < levels.len - 1 ? edge : 0})
    }
    if entry.levels[0].bytes > s.core[0].decoded_limit {
        return fail "texstream.add: coarsest level exceeds decode limit"
    }
    serial += 1
    entry.generation = serial
    at := s.core[0].free.pop() or s.core[0].entries.len
    if at == s.core[0].entries.len {
        s.core[0].entries.push(entry)
    } else {
        s.core[0].entries[at] = entry
    }
    s.core[0].stats.textures += 1
    return ok {slot: at, generation: serial}
}

// Prefix and dimensions match the texture-mips tool. For example the 256-wide
// level of a square "assets/stone" pyramid is assets/stone.256.png.
pub fun pyramid(s: *Service, prefix: &string, width, height: int, smallest: int = 256,
    linear: bool = true, mipmaps: bool = true) -> Texture or string {
    return build_levels(*s, prefix, width, height, smallest, linear, mipmaps, false)
}

// Convenience for existing native assets. This limits GPU residency and upload
// bandwidth, but re-reads and decodes the original when the level changes.
pub fun add_image(s: *Service, path: &string, width, height: int, smallest: int = 256,
    linear: bool = true, mipmaps: bool = true) -> Texture or string {
    when build.os == "web" {
        return fail "texstream.add_image: use prepared levels on web"
    }
    if !live(s) || texmip.byte_count(width, height, false) > s.core[0].decoded_limit {
        return fail "texstream.add_image: original exceeds decode limit"
    }
    return build_levels(*s, path, width, height, smallest, linear, mipmaps, true)
}

file fun build_levels(s: *Service, path: &string, width, height, smallest: int, linear, mipmaps, resize: bool) -> Texture or string {
    if path == "" || smallest < 1 || smallest > 16384 || texmip.byte_count(width, height) == 0 {
        return fail "texstream: invalid source name, dimensions or smallest level"
    }
    levels: list[Level]
    w, h := width, height
    for {
        edge := math.max(w, h)
        name := resize ? path.clone() : "{path}.{edge}.png".clone()
        levels.insert(0, {path: name, width: w, height: h})
        if edge <= smallest {
            break
        }
        w = math.max(w / 2, 1)
        h = math.max(h / 2, 1)
        if resize {
            // Native max_edge uses the original aspect ratio with truncation.
            next := math.max(w, h)
            w = math.max(1, width * next / math.max(width, height))
            h = math.max(1, height * next / math.max(width, height))
        }
    }
    return insert(*s, &levels, linear, mipmaps, resize)
}

fun current(entry: &Entry) -> int {
    return entry.detail.bytes != 0 ? entry.detail.level : entry.base.bytes != 0 ? 0 : -1
}

file fun ready(entry: &Entry) -> render.Texture? {
    if entry.detail.bytes != 0 {
        return entry.detail.texture
    }
    if entry.base.bytes != 0 {
        return entry.base.texture
    }
    return none
}

// Predict an inactive texture for a bounded number of rendered frames.
// Predictions never enter the visible set, extend a real sample, or spend
// memory reserved by one. A subsequent sample promotes a pending request.
pub fun prefetch(s: *Service, id: &Texture, pixels: f32, frames: int = 30) -> bool {
    if !valid(s, id) || !(pixels > 0) || frames < 1 || frames > 600 || s.core[0].stats.pressure_remaining > 0 {
        return false
    }
    if s.core[0].entries[id.slot].active && s.core[0].entries[id.slot].ahead == 0 {
        return false
    }
    if !s.core[0].entries[id.slot].active {
        s.core[0].entries[id.slot].active = true
        s.core[0].order.push({index: id.slot})
    }
    level := choose(s.core[0].entries[id.slot].levels, pixels)
    if s.core[0].entries[id.slot].wanted != level || s.core[0].entries[id.slot].ahead == 0 {
        s.core[0].entries[id.slot].wanted = level
        s.core[0].dirty = true
    }
    s.core[0].entries[id.slot].idle = 1
    s.core[0].entries[id.slot].ahead = frames + 1
    s.core[0].entries[id.slot].priority = -2147483647
    return true
}

// Report projected diameter (or the longest screen edge for 2D) in physical
// pixels on each visible frame. All users share the largest demand. Borrow the
// result for this frame only. The first request may return none.
pub fun sample(s: *Service, id: &Texture, pixels: f32, priority: int = 0) -> render.Texture? {
    if !valid(s, id) || !(pixels > 0) {
        return none
    }
    if !s.core[0].entries[id.slot].active {
        s.core[0].entries[id.slot].active = true
        s.core[0].order.push({index: id.slot})
        s.core[0].dirty = true
    }
    if s.core[0].entries[id.slot].ahead > 0 {
        s.core[0].entries[id.slot].ahead = 0
        s.core[0].dirty = true
    }
    return demand(*s.core[0].entries[id.slot], pixels, priority)
}

file fun demand(entry: *Entry, pixels: f32, priority: int) -> render.Texture? {
    if entry.pixels == 0 || priority > entry.next_priority {
        entry.next_priority = priority
    }
    entry.pixels = math.max(entry.pixels, pixels)
    return ready(entry)
}

pub fun peek(s: &Service, id: &Texture) -> render.Texture? {
    if valid(s, id) {
        return ready(s.core[0].entries[id.slot])
    }
    return none
}

pub fun info(s: &Service, id: &Texture) -> Info? {
    if !valid(s, id) {
        return none
    }
    entry := &s.core[0].entries[id.slot]
    level := current(entry)
    result: Info = {current: level, wanted: entry.wanted, target: entry.target, loading: -1,
        resident: entry.base.bytes + entry.detail.bytes, reserved: entry.pending.bytes, idle: entry.idle,
        visible: entry.active && entry.idle == 0, prefetched: entry.ahead > 0, limited: entry.target < math.min(entry.ceiling, entry.wanted), failed: entry.failure != ""}
    if level >= 0 {
        result.width = entry.levels[level].width
        result.height = entry.levels[level].height
    }
    if entry.pending.bytes > 0 {
        result.loading = entry.pending.level
        if state := loader.info(s.core[0].source, entry.pending.request) {
            result.uploaded = state.uploaded
        }
    }
    return result
}

pub fun error(s: &Service, id: &Texture) -> string {
    return valid(s, id) ? s.core[0].entries[id.slot].failure.clone() : "texstream: stale texture"
}

pub fun stats(s: &Service) -> Stats {
    if !live(s) {
        return {}
    }
    result := s.core[0].stats
    result.active = s.core[0].order.len
    return result
}

// Applied at the next pump, never while draw commands borrow today's textures.
pub fun set_budget(s: *Service, bytes: int) -> void or string {
    if !live(s) || bytes < 0 || bytes > 2147483647 {
        return fail "texstream.set_budget: invalid service or budget"
    }
    if s.core[0].stats.limit != bytes {
        s.core[0].stats.limit = bytes
        s.core[0].dirty = true
    }
    return ok
}

pub fun retry(s: *Service, id: &Texture) {
    if valid(s, id) {
        s.core[0].entries[id.slot].ceiling = s.core[0].entries[id.slot].levels.len - 1
        s.core[0].entries[id.slot].failure = ""
        s.core[0].dirty = true
    }
}
