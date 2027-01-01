package midi

import "std:binary"
import "std:sort"
import "std:strings"

// Only events needed for the note timeline survive the first pass.
// The aggregate limits apply across tracks, including discarded metadata.
pub const max_file = 16 * 1024 * 1024
const max_tracks = 512
const max_messages = 524288
const max_attacks = 131072

const tempo_event = 255
const meter_event = 254
const signature_event = 253

struct Event {
    tick: i64
    order, track, status, a, b, port: int
}

struct Sequence {
    events: list[Event]
    names: list[string]
    last: i64
    count, attacks, highest_port: int
}

struct Cursor {
    pos, end: int
}

fun byte_at(data: &string, c: *Cursor) -> int or string {
    if c.pos >= c.end {
        return fail "midi: truncated message"
    }
    c.pos += 1
    return ok int(data[c.pos - 1])
}

fun quantity(data: &string, c: *Cursor) -> int or string {
    value := 0
    for step in 0..4 {
        b := byte_at(data, *c)?
        value = value * 128 + b % 128
        if b < 128 {
            return ok value
        }
    }
    return fail "midi: delta or length exceeds four bytes"
}

fun chunk(data: &string, pos: int) -> Cursor or string {
    if pos < 0 || data.len - pos < 8 {
        return fail "midi: missing chunk header"
    }
    size := binary.read_u32_be(data, pos + 4)?
    if size > u32(data.len - pos - 8) {
        return fail "midi: truncated chunk"
    }
    return ok Cursor{pos + 8, pos + 8 + int(size)}
}

fun earlier(x, y: &Event) -> bool =
x.tick == y.tick ? x.order < y.order : x.tick < y.tick

fun track(data: &string, part: Cursor, n: int, seq: *Sequence) -> void or string {
    c := part
    tick := i64(0)
    seq.names.push("")
    running := 0
    port := 0
    prefix := seq.events.len
    for c.pos < c.end {
        seq.count += 1
        if seq.count > max_messages {
            return fail "midi: too many messages"
        }
        tick += i64(quantity(data, *c)?)
        status := byte_at(data, *c)?
        if status < 128 {
            if running == 0 {
                return fail "midi: missing channel status"
            }
            status = running
            c.pos -= 1
        }
        if status >= 240 {
            running = 0
            if status != 255 && status != 240 && status != 247 {
                return fail "midi: unexpected system status"
            }
            kind := status == 255 ? byte_at(data, *c)? : -1
            if kind > 127 {
                return fail "midi: invalid meta type"
            }
            size := quantity(data, *c)?
            if size > c.end - c.pos {
                return fail "midi: event exceeds track boundary"
            }
            if kind == 3 && size > 0 && size <= 192 && seq.names[n] == "" {
                // A trailing NUL is common even though SMF gives the
                // byte length explicitly. A missing name must not
                // shift the names of the following tracks.
                until := c.pos + size
                for until > c.pos && data[until - 1] == 0 {
                    until -= 1
                }
                name := &data[c.pos..until]
                if strings.valid_utf8(name) && !name.contains("\0") {
                    seq.names[n] = name.clone()
                }
            }
            if kind == 33 {
                if size != 1 || data[c.pos] >= 128 {
                    return fail "midi: invalid port"
                }
                port = int(data[c.pos])
                if port > seq.highest_port {
                    seq.highest_port = port
                }
                // Several score editors place the first port tag just
                // AFTER the program and controllers at tick zero. Route
                // this initial setup with its first notes only.
                if tick == 0 && prefix >= 0 {
                    for j in prefix..seq.events.len {
                        seq.events[j].port = port
                    }
                }
                prefix = -1
            }
            if kind == 47 {
                if size != 0 {
                    return fail "midi: invalid end of track"
                }
                if tick > seq.last {
                    seq.last = tick
                }
                return ok
            }
            // Optional notation hints. Preserve valid changes on any
            // track. A broken display hint must not silence a playable file.
            if kind == 88 && size == 4 && data[c.pos] != 0 && data[c.pos + 1] <= 7 {
                seq.events.push({tick, seq.count, n, meter_event, int(data[c.pos]), 1 << int(data[c.pos + 1]), 0})
            }
            if kind == 89 && size == 2 && data[c.pos + 1] <= 1 {
                raw := int(data[c.pos])
                fifths := raw > 127 ? raw - 256 : raw
                if fifths >= -7 && fifths <= 7 {
                    seq.events.push({tick, seq.count, n, signature_event, fifths, int(data[c.pos + 1]), 0})
                }
            }
            if kind == 81 {
                if size != 3 {
                    return fail "midi: invalid tempo length"
                }
                us := int(data[c.pos]) * 65536 + int(data[c.pos + 1]) * 256 + int(data[c.pos + 2])
                if us == 0 {
                    return fail "midi: zero tempo"
                }
                seq.events.push({tick, seq.count, n, tempo_event, us, 0, 0})
            }
            c.pos += size
            continue
        }
        running = status
        code := status / 16
        a := byte_at(data, *c)?
        b := code == 12 || code == 13 ? 0 : byte_at(data, *c)?
        if a >= 128 || b >= 128 {
            return fail "midi: invalid channel message"
        }
        if code == 8 || code == 9 {
            prefix = -1
        }
        if code == 9 && b > 0 {
            seq.attacks += 1
            if seq.attacks > max_attacks {
                return fail "midi: too many notes"
            }
        }
        if code == 8 || code == 9 || code == 12 || code == 14 || (code == 11 && keep_controller(a)) {
            seq.events.push({tick, seq.count, n, status, a, b, port})
        }
    }
    return fail "midi: missing end of track"
}

pub fun matches(data: &string) -> bool = data.len >= 4 && data[0..4] == "MThd"

pub fun decode(data: &string) -> Score or string {
    if data.len > max_file || !matches(data) {
        return fail "midi: expected a Standard MIDI File up to 16 MiB"
    }
    header := chunk(data, 0)?
    if header.end < 14 {
        return fail "midi: short header"
    }
    format := int(binary.read_u16_be(data, 8)?)
    count := int(binary.read_u16_be(data, 10)?)
    division := int(binary.read_u16_be(data, 12)?)
    if format > 1 || count < 1 || count > max_tracks || (format == 0 && count != 1) {
        return fail "midi: expected format 0 or 1 with 1 to 512 tracks"
    }
    score := Score{tracks: count}
    if division == 0 {
        return fail "midi: zero clock division"
    }
    if division < 32768 {
        score.ppq = division
    } else {
        fps := 256 - division / 256
        subframes := division % 256
        if subframes == 0 || (fps != 24 && fps != 25 && fps != 29 && fps != 30) {
            return fail "midi: invalid SMPTE division"
        }
        score.ticks_per_second = f64(subframes) * (fps == 29 ? f64(30000) / 1001 : f64(fps))
    }
    seq: Sequence
    pos := header.end
    n := 0
    chunks := 0
    for n < count {
        chunks += 1
        if chunks > 4096 {
            return fail "midi: too many chunks"
        }
        part := chunk(data, pos)?
        if data[pos..pos + 4] == "MTrk" {
            track(data, part, n, *seq)?
            n += 1
        }
        pos = part.end
    }
    score.names = seq.names.take()
    sort.by(*seq.events, earlier)
    build(*score, &seq)?
    return ok score
}
