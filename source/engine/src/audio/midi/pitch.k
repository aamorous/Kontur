package midi

pub struct Bend {
    pub at: f64
    pub semitones: f32
}

pub struct Curve {
    pub points: list[Bend]
}

struct Wheel {
    msb, lsb: int
    position, whole, cents: int
}

fun keep_controller(cc: int) -> bool =
cc == 6 || cc == 38 || cc == 64 || (cc >= 98 && cc <= 101) ||
cc == 120 || cc == 121 || cc >= 123

fun write_bend(curve: *Curve, wheel: Wheel, at: f64) {
    magnitude := f32(wheel.whole) + f32(wheel.cents) * 0.01
    delta := magnitude * f32(wheel.position) / (wheel.position < 0 ? 8192 : 8191)
    last := curve.points.len - 1
    if last >= 0 && curve.points[last].at == at {
        curve.points.pop()
        last -= 1
    }
    previous := last >= 0 ? curve.points[last].semitones : f32(0)
    if previous != delta {
        curve.points.push({at, delta})
    }
}

// Registered parameter 0,0 selects pitch bend sensitivity. Other
// registered or device-specific parameters must not change the range.
fun parameter(curve: *Curve, w: *Wheel, cc, value: int, at: f64) {
    if cc == 101 {
        w.msb = value
    } else if cc == 100 {
        w.lsb = value
    } else if cc == 98 || cc == 99 || cc == 121 {
        w.msb = 127
        w.lsb = 127
        if cc == 121 {
            w.position = 0
            write_bend(*curve, w, at)
        }
    } else if w.msb == 0 && w.lsb == 0 && (cc == 6 || cc == 38) {
        if cc == 6 {
            w.whole = value
        } else {
            w.cents = value
        }
        write_bend(*curve, w, at)
    }
}

// MIDI holds the last wheel position until another is received. Looking
// backwards from a seek must yield the same pitch as playing from zero.
pub fun shift(s: &Score, channel: int, at: f64, port: int = 0) -> f32 {
    if channel < 0 || channel > 15 || port < 0 || port >= s.curves.len / 16 || !(at >= 0) {
        return 0
    }
    points := &s.curves[port * 16 + channel].points
    lo := 0
    hi := points.len
    for lo < hi {
        mid := lo + (hi - lo) / 2
        if points[mid].at <= at {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    return lo == 0 ? f32(0) : points[lo - 1].semitones
}
