// Workers return owners. Only the main-thread service publishes GPU resources.
package loader

import "std:time"
import "std:math"
import "std:strings"
import "std:heap"

when build.os == "web" {
    import "transfer"
} else {
    import "std:http"
}
import "assets"
import "image"
import "pcm"
import "engine:internal/render"
import "system"
import "services"
import "texmip"

pub enum Kind {
    Bytes
    Texture
    Sound
}

pub enum Stage {
    Queued
    Loading
    Uploading
    Ready
    Failed
    Canceled
}

pub struct Config {
    pub capacity, workers, encoded_limit, decoded_limit, resident_limit: int
    pub timeout: f64
}

pub struct Options {
    pub priority: int
    pub linear, mipmaps: bool
    pub max_texture_edge: int
}

pub struct Info {
    pub stage: Stage
    pub kind: Kind
    pub received, total, bytes, references, width, height: int
    pub uploaded: int
    // CPU wall time spent submitting successful streamed chunks to the driver.
    pub upload_calls: int
    pub upload_ns, max_upload_ns: i64
}

struct Control {
    canceled: bool
    received, total: int
    when build.os == "web" {
        transport: u32
    }
}

struct Decoded {
    ok: bool
    data: string
    pixels: list[u8]
    when build.os == "web" {
        web_level: transfer.Request
    }
    width, height: int
    pcm: pcm.PCM
    failure: string?
}

// The native allocation belongs to this worker. Only owned Kontur
// values may cross the task boundary, including on cancellation.
file fun decoded_image(bitmap: &image.Bitmap) -> Decoded {
    switch pixels in image.pixels_copy(bitmap) {
    case ok:
        return {ok: true, width: bitmap.width, height: bitmap.height, pixels: pixels}
    case fail:
        return {failure: pixels}
    }
}

struct Entry {
    path, key, error: string
    kind: Kind
    stage: Stage
    options: Options
    references, bytes, received, total, width, height: int
    expected_width, expected_height, uploaded: int
    upload_calls: int
    upload_ns, max_upload_ns: i64
    control: mutex[Control]
    job: task[Decoded]
    decoded: Decoded
    texture: render.Texture
}

struct Token {
    slot: int
}

pub distinct Request: handle[Token]

struct Queued {
    id: Request
    slot, priority: int
}

struct Core {
    entries: list[Entry]
    free: list[int]
    queued: list[Queued]
    active: list[int]
    handles: pool[Token]
    keys: map[string, Request]
    config: Config
    running, resident, waiting, upload_after: int
    retired: list[task[Decoded]]
    registration: services.Registration
    closed: bool
}

pub struct Service {
    core: list[Core]
}

pub fun open(capacity: int = 128, workers: int = 2, encoded_limit: int = 8388608,
    decoded_limit: int = 4194304, resident_limit: int = 67108864, timeout: f64 = 20) -> Service or string {
    if capacity < 1 || capacity > 65536 || workers < 1 || workers > 32 || encoded_limit < 1 ||
    decoded_limit < 4 || resident_limit < decoded_limit || !(timeout > 0 && timeout <= 600) {
        return fail "loader.open: invalid capacity, workers, memory limits or timeout"
    }
    s: Service
    s.core.push({config: {capacity, workers, encoded_limit, decoded_limit, resident_limit, timeout}, registration: services.empty_registration()})
    s.core[0].keys.reserve(capacity)
    s.core[0].entries.reserve(capacity)
    s.core[0].free.reserve(capacity)
    s.core[0].queued.reserve(capacity)
    s.core[0].active.reserve(capacity)
    s.core[0].retired.reserve(workers)
    for i in 0..capacity {
        s.core[0].entries.push({})
        s.core[0].free.push(capacity - 1 - i)
    }
    unsafe {
        s.core[0].registration = services.register(addr(s.core[0]), {pump: pump_hook, pending: pending_hook, close: close_hook})?
    }
    return ok s
}

@drop
file fun drop_service(s: *Service) {
    close(*s)
}

file fun canceled(control: &mutex[Control]) -> bool {
    lock *control {
        return control.canceled
    }
}

file fun cancel_control(control: &mutex[Control]) {
    when build.os == "web" {
        transport: u32
    }
    lock *control {
        control.canceled = true
        when build.os == "web" {
            transport = control.transport
        }
    }
    when build.os == "web" {
        transfer.cancel_id(transport)
    }
}

file fun decode_data(data: string, kind: &Kind, decoded_limit: int, control: &mutex[Control], max_texture_edge: int = 0) -> Decoded {
    if canceled(control) {
        return {}
    }
    if kind == Kind.Texture {
        switch result_value in image.decode(&data, u64(decoded_limit), max_texture_edge) {
        case fail:
            failure := result_value

            return {failure: failure}

        case ok:
            bitmap := result_value

            return decoded_image(&bitmap)
        }
    }
    if kind == Kind.Sound {
        switch result_value_1 in pcm.decode(&data, decoded_limit / 4) {
        case fail:
            failure := result_value_1

            return {failure: failure}

        case ok:
            decoded_pcm := result_value_1

            return {ok: true, pcm: decoded_pcm}
        }
    }
    return {
        ok: true, data: data.take()
    }
}
when build.os == "web" {
    file fun transport_work(path: &string, kind: &Kind, encoded_limit, decoded_limit: int, timeout: f64, control: &mutex[Control],
        width, height: int = 0, mipmaps: bool = false) -> Decoded {
        decode_image := kind == Kind.Texture
        switch result_value_2 in transfer.start(path, decode_image, encoded_limit, decoded_limit, int(timeout * 1000), mipmaps: mipmaps) {
        case fail:
            failure := result_value_2

            return {failure: failure}

        case ok:
            request := result_value_2

            stopped := false
            lock *control {
                control.transport = transfer.identifier(request)
                stopped = control.canceled
            }
            if stopped {
                transfer.cancel_id(transfer.identifier(request))
                return {}
            }
            // Fetch and image decoding already run in the browser Worker.
            for {
                state := transfer.info(request)
                lock *control {
                    control.received = state.received
                    control.total = state.total
                }
                if canceled(control) {
                    transfer.cancel_id(transfer.identifier(request))
                    return {}
                }
                if state.state == transfer.State.Ready {
                    if width > 0 {
                        if state.width != width || state.height != height || state.bytes != decoded_limit {
                            return {failure: "loader: streamed image does not match the requested dimensions"}
                        }
                        return {ok: true, width: width, height: height, web_level: request}
                    }
                    break
                }
                if state.state != transfer.State.Loading {
                    return {failure: "loader: {transfer.error(request)}".clone()}
                }
                time.sleep(0.002)
            }
            switch result_value_3 in transfer.take(request) {
            case fail:
                take_error := result_value_3

                return {failure: take_error}

            case ok:
                buffer := result_value_3

                if decode_image {
                    switch result_value_4 in image.adopt_rgba(buffer.width, buffer.height, transfer.data(buffer), transfer.length(buffer)) {
                    case fail:
                        adopt_error := result_value_4

                        return {failure: adopt_error}

                    case ok:
                        bitmap := result_value_4

                        _ = transfer.detach(*buffer)
                        return decoded_image(bitmap)
                    }
                }
                data: string
                count := transfer.length(buffer)
                data.reserve(count)
                unsafe {
                    source := transfer.data(buffer)
                    for i in 0..count {
                        data.push(source[i])
                    }
                }
                return decode_data(data.take(), kind, decoded_limit, control)
            }
        }
    }
} else {
    file fun http_work(path: &string, encoded_limit: int, timeout: f64, control: &mutex[Control]) -> string or string {
        request := http.get(path, timeout: timeout, max_bytes: encoded_limit)
        since := time.now()
        for {
            if canceled(control) {
                return fail "loader: request canceled"
            }
            if time.since(since) >= timeout {
                return fail "loader: request timed out"
            }
            response := http.done(*request)
            received, total := http.progress(&request)
            lock *control {
                control.received = received
                control.total = total
            }
            if ready := response {
                switch result_value_5 in ready {
                case fail:
                    reason := result_value_5
                    return fail reason
                case ok:
                    result := result_value_5
                    if result.status < 200 || result.status >= 300 {
                        return fail "loader: HTTP {result.status}"
                    }
                    return ok result.body.take()
                }
            }
            time.sleep(0.002)
        }
    }
}

file fun read_work(path: &string, kind: &Kind, encoded_limit, decoded_limit: int, timeout: f64, control: &mutex[Control], max_texture_edge: int) -> Decoded {
    if canceled(control) {
        return {}
    }
    when build.os == "web" {
        return transport_work(path, kind, encoded_limit, decoded_limit, timeout, control)
    }
    data: string
    if strings.starts(path, "https://") || strings.starts(path, "http://") {
        when build.os != "web" {
            switch result_value_6 in http_work(path, encoded_limit, timeout, control) {
            case fail:
                failure := result_value_6

                return {failure: failure}

            case ok:
                loaded := result_value_6

                data = loaded.take()
            }
        }
    } else {
        switch result_value_7 in assets.read(path, encoded_limit) {
        case fail:
            failure := result_value_7

            return {failure: failure}

        case ok:
            loaded := result_value_7

            data = loaded.take()
        }
    }
    lock *control {
        control.received = data.len
        control.total = data.len
    }
    return decode_data(data.take(), kind, decoded_limit, control, max_texture_edge)
}

file fun work(path: string, kind: &Kind, encoded_limit, decoded_limit: int, timeout: f64, control: &mutex[Control], max_texture_edge, width, height: int, mipmaps: bool) -> Decoded {
    when build.os == "web" {
        if width > 0 {
            if canceled(control) {
                return {}
            }
            return transport_work(path, kind, encoded_limit, texmip.byte_count(width, height, mipmaps), timeout, control, width, height, mipmaps)
        }
    }
    decoded := read_work(&path, kind, encoded_limit, decoded_limit, timeout, control, max_texture_edge)
    if width == 0 || !decoded.ok {
        return decoded
    }
    if decoded.width != width || decoded.height != height {
        return {failure: "loader: streamed image does not match the requested dimensions"}
    }
    if mipmaps && !canceled(control) {
        switch reason in texmip.append_chain(*decoded.pixels, width, height) {
        case fail:
            return {failure: reason}
        case ok:
        }
    }
    return decoded
}

file fun slot(s: &Service, id: &Request) -> int {
    if s.core.len > 0 && !s.core[0].closed {
        if token := s.core[0].handles.get(id) {
            return token.slot
        }
    }
    return -1
}

pub fun request(s: *Service, path: &string, kind: &Kind = Kind.Bytes, options: &Options = {linear: true}) -> Request or string {
    return request_impl(*s, path, kind, options, 0, 0)
}

// Explicit dimensions reserve the whole mip chain before the first upload.
// The worker verifies the file and generates the smaller mips. Only a complete
// texture is returned by texture(), even across a cancellation or GPU error.
pub fun request_level(s: *Service, path: &string, width, height: int, options: &Options = {linear: true, mipmaps: true}) -> Request or string {
    bytes := texmip.byte_count(width, height, options.mipmaps)
    if bytes == 0 || s.core.len == 0 || bytes > s.core[0].config.decoded_limit {
        return fail "loader.request_level: invalid size or decoded image limit exceeded"
    }
    return request_impl(*s, path, Kind.Texture, options, width, height)
}

file fun request_impl(s: *Service, path: &string, kind: &Kind, options: &Options, width, height: int) -> Request or string {
    if s.core.len == 0 || s.core[0].closed {
        return fail "loader.request: service is closed"
    }
    if path == "" || path.len > 8192 {
        return fail "loader.request: invalid path"
    }
    for byte in &path {
        if byte == 0 {
            return fail "loader.request: NUL in path"
        }
    }
    if options.max_texture_edge < 0 || options.max_texture_edge > 16384 || (kind != Kind.Texture && options.max_texture_edge != 0) {
        return fail "loader.request: invalid texture dimension limit"
    }
    when build.os == "web" {
        if options.max_texture_edge != 0 {
            return fail "loader.request: texture downsampling is available on native targets"
        }
    }
    key := "{int(kind)}:{options.linear}:{options.mipmaps}:{options.max_texture_edge}:{width}:{height}:{path}"
    if id := s.core[0].keys.get(key) {
        i := slot(s, id)
        if i >= 0 {
            s.core[0].entries[i].references += 1
            return ok id
        }
    }
    if s.core[0].free.len == 0 {
        return fail "loader.request: request pool is full"
    }
    i := s.core[0].free.pop() or -1
    assert(i >= 0)
    s.core[0].entries[i] = {path: path.clone(), key: key.clone(), kind: kind, options: options, references: 1, control: mutex[Control]({}), expected_width: width, expected_height: height}
    id := Request(s.core[0].handles.add({slot: i}))
    s.core[0].keys[key] = id
    enqueue(*s.core[0], {id: id, slot: i, priority: options.priority})
    return ok id
}

pub fun info(s: &Service, id: &Request) -> Info? {
    i := slot(s, id)
    if i < 0 {
        return none
    }
    entry := &s.core[0].entries[i]
    result: Info = {stage: entry.stage, kind: entry.kind, bytes: entry.bytes, references: entry.references,
        width: entry.width, height: entry.height, uploaded: entry.uploaded,
        upload_calls: entry.upload_calls, upload_ns: entry.upload_ns, max_upload_ns: entry.max_upload_ns}
    control := entry.control.clone()
    when build.os == "web" {
        transport: u32
    }
    lock *control {
        result.received = control.received
        result.total = control.total
        when build.os == "web" {
            transport = control.transport
        }
    }
    when build.os == "web" {
        if entry.stage == Stage.Loading && transport != 0 {
            progress := transfer.info_id(transport)
            if progress.state != transfer.State.Invalid {
                result.received = progress.received
                result.total = progress.total
            }
        }
    }
    return result
}

pub fun error(s: &Service, id: &Request) -> string {
    i := slot(s, id)
    return i < 0 ? "loader: stale request" : s.core[0].entries[i].error.clone()
}

pub fun texture(s: &Service, id: &Request) -> render.Texture? {
    i := slot(s, id)
    if i < 0 {
        return none
    }
    if s.core[0].entries[i].stage == Stage.Ready && s.core[0].entries[i].kind == Kind.Texture {
        return s.core[0].entries[i].texture
    }
    return none
}

pub fun bytes(s: &Service, id: &Request) -> &string? {
    i := slot(s, id)
    if i < 0 {
        return none
    }
    if s.core[0].entries[i].stage == Stage.Ready && s.core[0].entries[i].kind == Kind.Bytes {
        return s.core[0].entries[i].decoded.data[0..]
    }
    return none
}

pub fun take_sound(s: *Service, id: &Request) -> pcm.PCM or string {
    i := slot(s, id)
    if i >= 0 && s.core[0].entries[i].stage == Stage.Ready && s.core[0].entries[i].kind == Kind.Sound && s.core[0].entries[i].references == 1 {
        result := s.core[0].entries[i].decoded.pcm.take()
        s.core[0].entries[i].stage = Stage.Canceled
        s.core[0].resident -= s.core[0].entries[i].bytes
        s.core[0].entries[i].bytes = 0
        return ok result
    }
    return fail "loader.take_sound: ready sound with exactly one reference required"
}

pub fun cancel(s: *Service, id: &Request) {
    i := slot(s, id)
    if i < 0 {
        return
    }
    cancel_control(s.core[0].entries[i].control)
    if s.core[0].entries[i].stage == Stage.Queued || s.core[0].entries[i].stage == Stage.Uploading {
        if s.core[0].entries[i].stage == Stage.Queued {
            s.core[0].waiting -= 1
            if s.core[0].waiting == 0 {
                s.core[0].queued.clear()
            }
        } else {
            deactivate(*s.core[0], i)
            discard_partial(*s.core[0].entries[i])
        }
        s.core[0].resident -= s.core[0].entries[i].bytes
        s.core[0].entries[i].bytes = 0
        s.core[0].entries[i].decoded = {}
        s.core[0].entries[i].stage = Stage.Canceled
    }
}

pub fun release(s: *Service, id: &Request) {
    i := slot(s, id)
    if i < 0 {
        return
    }
    s.core[0].entries[i].references -= 1
    if s.core[0].entries[i].references > 0 {
        return
    }
    cancel(*s, id)
    if s.core[0].entries[i].stage == Stage.Loading {
        // A released worker may still be inside I/O/decode. Keep its slot in
        // the concurrency budget until it actually exits, without keeping Core.
        s.core[0].retired.push(s.core[0].entries[i].job.take())
        deactivate(*s.core[0], i)
    }
    if s.core[0].entries[i].texture != {} {
        _ = system.texture_free(s.core[0].entries[i].texture)
    }
    s.core[0].resident -= s.core[0].entries[i].bytes
    s.core[0].keys.remove(s.core[0].entries[i].key)
    s.core[0].entries[i] = {}
    s.core[0].handles.remove(id)
    s.core[0].free.push(i)
}

file fun pending_hook(raw: ptr[void]) -> bool {
    unsafe {
        core := ptr[Core](raw)
        return pending(core[0])
    }
}

file fun pump_hook(raw: ptr[void], budget: *services.Budget) -> bool {
    unsafe {
        core := ptr[Core](raw)
        return pump_core(*core[0], *budget)
    }
}

file fun close_hook(raw: ptr[void]) {
    unsafe {
        core := ptr[Core](raw)
        close_core(*core[0])
    }
}

struct Completion {
    changed, finished: bool
    resident: int
}

file fun discard_partial(entry: *Entry) {
    if entry.texture != {} {
        _ = system.texture_free(entry.texture)
        entry.texture = {}
    }
    entry.uploaded = 0
}

file fun upload_part(entry: *Entry, count: int) -> render.Texture or string {
    if entry.expected_width == 0 {
        return system.texture(entry.width, entry.height, entry.decoded.pixels, entry.options.linear, entry.options.mipmaps)
    }
    when build.os == "web" {
        part := transfer.read_window(entry.decoded.web_level, entry.uploaded, count)?
        unsafe {
            source := transfer.data(part)
            return system.texture_chunk(entry.texture, entry.width, entry.height, entry.options.linear, entry.options.mipmaps,
                entry.uploaded, source[0..count])
        }
    }
    return system.texture_chunk(entry.texture, entry.width, entry.height, entry.options.linear, entry.options.mipmaps,
        entry.uploaded, entry.decoded.pixels[entry.uploaded..entry.uploaded + count])
}

file fun advance(entry: *Entry, config: &Config, resident: int, budget: *services.Budget) -> Completion {
    result: Completion
    if entry.stage == Stage.Loading {
        control := entry.control.clone()
        lock *control {
            if control.received != entry.received || control.total != entry.total {
                result.changed = true
            }
            entry.received = control.received
            entry.total = control.total
        }
    }
    if entry.stage == Stage.Loading && entry.job.ready() {
        entry.decoded = entry.job.wait()
        result.finished = true
        result.changed = true
        if canceled(entry.control) {
            entry.decoded = {}
            entry.stage = Stage.Canceled
        }
        else if entry.decoded.failure != none || !entry.decoded.ok {
            entry.error = entry.decoded.failure.take() or "loader: worker failed"
            entry.decoded = {}
            entry.stage = Stage.Failed
        } else {
            if entry.kind == Kind.Texture {
                entry.width = entry.decoded.width
                entry.height = entry.decoded.height
                entry.bytes = entry.decoded.pixels.len
                when build.os == "web" {
                    if entry.expected_width > 0 {
                        entry.bytes = texmip.byte_count(entry.width, entry.height, entry.options.mipmaps)
                    }
                }
            } else {
                entry.bytes = entry.kind == Kind.Sound ? entry.decoded.pcm.samples.len * 4 : entry.decoded.data.len
            }
            if entry.bytes > config.resident_limit - resident {
                entry.error = "loader: resident memory limit"
                entry.bytes = 0
                entry.decoded = {}
                entry.stage = Stage.Failed
            } else {
                result.resident += entry.bytes
                entry.stage = entry.kind == Kind.Texture ? Stage.Uploading : Stage.Ready
            }
        }
    }
    if entry.stage != Stage.Uploading {
        return result
    }
    count := entry.bytes - entry.uploaded
    too_large := false
    if entry.expected_width != 0 {
        count = math.min(count, math.min(4194304, budget.bytes_left))
        count -= count % 4
        // A short remainder or an intentional pause can recover next frame.
        // A positive configured limit smaller than one RGBA pixel cannot.
        if count == 0 {
            limit := services.upload_limit()
            too_large = limit > 0 && limit < 4
        }
    } else {
        too_large = count > services.upload_limit()
    }
    if too_large {
        discard_partial(*entry)
        entry.error = "loader: image exceeds the per-frame upload limit"
        entry.decoded = {}
        result.resident -= entry.bytes
        entry.bytes = 0
        entry.stage = Stage.Failed
        result.changed = true
        return result
    }
    if count > 0 && services.available(budget, count) {
        if entry.expected_width > 0 && entry.uploaded == 0 && entry.bytes >= 4194304 {
            switch storage in system.prepare_storage(entry.texture, entry.width, entry.height, entry.options.linear, entry.options.mipmaps) {
            case fail:
                discard_partial(*entry)
                entry.decoded = {}
                entry.error = storage
                result.resident -= entry.bytes
                entry.bytes = 0
                entry.stage = Stage.Failed
                result.changed = true
                return result
            case ok:
                destination, ready := storage
                entry.texture = destination
                if !ready {
                    return result
                }
            }
        }
        started: i64
        if entry.expected_width > 0 {
            started = time.now()
        }
        uploaded := upload_part(*entry, count)
        services.spend(*budget, count)
        result.changed = true
        switch value in uploaded {
        case fail:
            discard_partial(*entry)
            entry.decoded = {}
            entry.error = value
            result.resident -= entry.bytes
            entry.bytes = 0
            entry.stage = Stage.Failed
        case ok:
            if entry.expected_width > 0 {
                ns := time.now() - started
                entry.upload_calls += 1
                entry.upload_ns += ns
                entry.max_upload_ns = math.max(entry.max_upload_ns, ns)
            }
            entry.texture = value
            entry.uploaded += count
            if entry.uploaded == entry.bytes {
                entry.decoded = {}
                entry.stage = Stage.Ready
            }
        }
    }
    return result
}

file fun start(entry: *Entry, config: &Config) {
    decoded_limit := config.decoded_limit
    if entry.kind == Kind.Texture && entry.options.max_texture_edge == 0 {
        decoded_limit = entry.expected_width > 0 ? entry.expected_width * entry.expected_height * 4 : math.min(decoded_limit, services.upload_limit())
    }
    entry.job = task work(entry.path.clone(), entry.kind, config.encoded_limit, decoded_limit,
        config.timeout, entry.control.clone(), entry.options.max_texture_edge, entry.expected_width, entry.expected_height, entry.options.mipmaps)
    entry.stage = Stage.Loading
}

file fun earlier(a, b: &Queued) -> bool {
    return a.priority > b.priority || (a.priority == b.priority && a.slot < b.slot)
}

// A canceled request can be released and its slot reused before dispatch.
// Check the generation as well as the stage before using its priority.
file fun still_queued(core: &Core, item: &Queued) -> bool {
    return core.handles.has(item.id) && core.entries[item.slot].stage == Stage.Queued
}

file fun enqueue(core: *Core, item: &Queued) {
    // Cancellation is lazy. Reclaim dead keys before the bounded heap fills
    // and keep its size proportional to the number of pending requests.
    if core.queued.len >= core.config.capacity || core.queued.len > 2 * core.waiting + 16 {
        keep := 0
        for i in 0..core.queued.len {
            if still_queued(core, core.queued[i]) {
                core.queued[keep] = core.queued[i]
                keep += 1
            }
        }
        for core.queued.len > keep {
            core.queued.pop()
        }
        heap.build(*core.queued, earlier)
    }
    heap.push(*core.queued, item, earlier)
    core.waiting += 1
}

file fun active_index(active: &list[int], slot: int) -> int {
    lo, hi := 0, active.len
    for lo < hi {
        mid := (lo + hi) / 2
        if active[mid] < slot {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    return lo
}

file fun deactivate(core: *Core, slot: int) {
    at := active_index(core.active, slot)
    assert(at < core.active.len && core.active[at] == slot)
    core.active.remove(at)
}

file fun pending(core: &Core) -> bool {
    return !core.closed && (core.waiting > 0 || core.active.len > 0 || core.retired.len > 0)
}

// One multi-frame upload must not monopolize a single-operation frame budget.
// Rotate among decoded levels. Ordinary requests retain their slot order.
file fun next_level(core: &Core) -> int {
    if core.upload_after == 0 || core.active.len < 2 {
        return -1
    }
    for i in &core.active {
        e := &core.entries[i]
        if e.expected_width == 0 {
            break
        }
        if i >= core.upload_after && e.stage == Stage.Uploading {
            return i
        }
    }
    return -1
}

file fun advance_slot(core: *Core, i: int, budget: *services.Budget) -> bool {
    before := budget.operations_left
    completion := advance(*core.entries[i], core.config, core.resident, *budget)
    if budget.operations_left < before {
        core.upload_after = core.entries[i].expected_width > 0 ? i + 1 : 0
    }
    if completion.finished {
        core.running -= 1
    }
    core.resident += completion.resident
    return completion.changed
}

file fun pump_core(core: *Core, budget: *services.Budget) -> bool {
    if !pending(core) {
        return false
    }
    changed := false
    i := core.retired.len
    for i > 0 {
        i -= 1
        if core.retired[i].ready() {
            _ = core.retired[i].wait()
            core.retired.remove(i)
            core.running -= 1
            changed = true
        }
    }
    first := next_level(core)
    if first >= 0 && advance_slot(*core, first, *budget) {
        changed = true
    }
    // Keep the slot list sorted even when a level was advanced out of turn.
    keep := 0
    for index in 0..core.active.len {
        i := core.active[index]
        if i != first && advance_slot(*core, i, *budget) {
            changed = true
        }
        if core.entries[i].stage == Stage.Loading || core.entries[i].stage == Stage.Uploading {
            core.active[keep] = i
            keep += 1
        }
    }
    for core.active.len > keep {
        core.active.pop()
    }
    for core.waiting > 0 && core.running < core.config.workers {
        next := heap.pop(*core.queued, earlier) or break
        if !still_queued(core, next) {
            continue
        }
        core.waiting -= 1
        core.active.insert(active_index(core.active, next.slot), next.slot)
        start(*core.entries[next.slot], core.config)
        core.running += 1
        changed = true
    }
    return changed
}

file fun close_core(core: *Core) {
    if core.closed {
        return
    }
    core.closed = true
    services.unregister(core.registration)
    for entry in &core.entries {
        if entry.references == 0 {
            continue
        }
        cancel_control(entry.control)
        if entry.texture != {} {
            _ = system.texture_free(entry.texture)
        }
    }
    core.entries = {}
    core.retired = {}
    core.keys = {}
    core.handles = {}
    core.free = {}
    core.active = {}
    core.queued = {}
    core.running = 0
    core.resident = 0
    core.waiting = 0
}

pub fun close(s: *Service) {
    if s.core.len > 0 {
        close_core(*s.core[0])
        s.core = {}
    }
}
