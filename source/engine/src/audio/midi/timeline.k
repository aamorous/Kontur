package midi

// start, up and end are seconds from the start of the file. up is the
// key release. end includes hold pedal time and immediate sound cuts.
// Track, channel, port, pitch and program numbers are all zero-based.
pub struct Note {
    pub tick: i64
    pub start, up, end: f64
    pub track, channel, pitch, velocity, program, port: int
}

pub struct Tempo {
    pub tick: i64
    pub at: f64
    pub micros: int
    // SMPTE time divisions need a separate integrated musical clock.
    quarters: f64
}

pub struct Meter {
    pub tick: i64
    pub numerator, denominator: int
}

pub struct Signature {
    pub tick: i64
    pub fifths: int
    pub minor: bool
}

pub struct Score {
    pub ppq, tracks: int
    pub ticks_per_second, duration: f64
    pub tempos: list[Tempo]
    pub notes: list[Note]
    pub names: list[string]
    pub curves: list[Curve]
    pub meters: list[Meter]
    pub signatures: list[Signature]
}

// FIFO per key for overlapping note-ons, plus one stack of sustained
// voices per channel. Store note indices plus one, so zero means empty.
// A note leaves the FIFO before joining the stack and can reuse its link.
struct Keys {
    first, last: list[int]
    down, held, program: list[int]
    pedal: list[bool]
    link: list[int]
}

fun attack(s: *Score, k: *Keys, e: Event, ch: int, at: f64) {
    key := ch * 128 + e.a
    id := s.notes.len + 1
    s.notes.push({e.tick, at, at, at, e.track, ch % 16, e.a, e.b, k.program[ch], e.port})
    k.link.push(0)
    tail := k.last[key]
    if tail != 0 {
        k.link[tail - 1] = id
    } else {
        k.first[key] = id
    }
    k.last[key] = id
    k.down[ch] += 1
}

fun release(s: *Score, k: *Keys, ch, key: int, at: f64) {
    id := k.first[key]
    if id == 0 {
        return
    }
    i := id - 1
    k.first[key] = k.link[i]
    if k.first[key] == 0 {
        k.last[key] = 0
    }
    k.down[ch] -= 1
    s.notes[i].up = at
    if k.pedal[ch] {
        k.link[i] = k.held[ch]
        k.held[ch] = id
    } else {
        s.notes[i].end = at
    }
}

fun silence_tails(s: *Score, k: *Keys, ch: int, at: f64) {
    for k.held[ch] != 0 {
        i := k.held[ch] - 1
        k.held[ch] = k.link[i]
        s.notes[i].end = at
    }
}

fun release_channel(s: *Score, k: *Keys, ch: int, at: f64) {
    if k.down[ch] == 0 {
        return
    }
    for key in (ch * 128)..((ch + 1) * 128) {
        for k.first[key] != 0 {
            release(*s, *k, ch, key, at)
        }
    }
}

fun control(s: *Score, k: *Keys, ch, cc, value: int, at: f64) {
    if cc == 64 || cc == 121 {
        k.pedal[ch] = cc == 64 && value >= 64
        if !k.pedal[ch] {
            silence_tails(*s, *k, ch, at)
        }
    } else if cc == 120 || cc >= 123 {
        // All Notes Off respects the hold pedal. All Sound Off is instant,
        // but the pedal setting still applies to subsequent notes.
        release_channel(*s, *k, ch, at)
        if cc == 120 {
            silence_tails(*s, *k, ch, at)
        }
    }
}

fun seconds(s: &Score, tick: i64) -> f64 {
    if s.ppq == 0 {
        return f64(tick) / s.ticks_per_second
    }
    t := s.tempos[s.tempos.len - 1]
    return t.at + f64(tick - t.tick) * f64(t.micros) / (1000000 * f64(s.ppq))
}

fun build(s: *Score, seq: &Sequence) -> void or string {
    k: Keys
    lanes := (seq.highest_port + 1) * 16
    wheels: list[Wheel]
    for ch in 0..lanes {
        wheels.push({msb: 127, lsb: 127, whole: 2})
        s.curves.push({})
        k.down.push(0)
        k.held.push(0)
        k.program.push(0)
        k.pedal.push(false)
    }
    for key in 0..(lanes * 128) {
        k.first.push(0)
        k.last.push(0)
    }
    s.tempos.push({0, 0, 500000})
    for e in &seq.events {
        at := seconds(s, e.tick)
        if e.status == meter_event {
            meter := Meter{e.tick, e.a, e.b}
            if s.meters.len > 0 && s.meters[s.meters.len - 1].tick == e.tick {
                s.meters[s.meters.len - 1] = meter
            } else {
                s.meters.push(meter)
            }
            continue
        }
        if e.status == signature_event {
            signature := Signature{e.tick, e.a, e.b == 1}
            if s.signatures.len > 0 && s.signatures[s.signatures.len - 1].tick == e.tick {
                s.signatures[s.signatures.len - 1] = signature
            } else {
                s.signatures.push(signature)
            }
            continue
        }
        if e.status == tempo_event {
            t := Tempo{e.tick, at, e.a}
            last := s.tempos.len - 1
            if s.ppq == 0 {
                previous := s.tempos[last]
                t.quarters = previous.quarters + (at - previous.at) * 1000000 / f64(previous.micros)
            }
            if s.tempos[last].tick == e.tick {
                s.tempos[last] = t
            } else {
                s.tempos.push(t)
            }
            continue
        }
        ch := 16 * e.port + e.status % 16
        code := e.status / 16
        if code == 8 || (code == 9 && e.b == 0) {
            release(*s, *k, ch, ch * 128 + e.a, at)
        } else if code == 9 {
            attack(*s, *k, e, ch, at)
        } else if code == 11 {
            control(*s, *k, ch, e.a, e.b, at)
            parameter(*s.curves[ch], *wheels[ch], e.a, e.b, at)
        } else if code == 12 {
            k.program[ch] = e.a
        } else if code == 14 {
            wheels[ch].position = e.a + 128 * e.b - 8192
            write_bend(*s.curves[ch], wheels[ch], at)
        }
    }
    s.duration = seconds(s, seq.last)
    if s.duration > 86400 {
        return fail "midi: duration exceeds 24 hours"
    }
    for ch in 0..lanes {
        release_channel(*s, *k, ch, s.duration)
        silence_tails(*s, *k, ch, s.duration)
    }
    return ok
}
