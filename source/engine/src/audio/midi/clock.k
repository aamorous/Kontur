package midi

fun beat(s: &Score, t: Tempo) -> f64 =
s.ppq > 0 ? f64(t.tick) / f64(s.ppq) : t.quarters

// Score-clock conversion for visualisation, seeking and practice loops.
// Fractional quarter notes preserve positions across tempo boundaries.
pub fun quarters_at(s: &Score, at: f64) -> f64 {
    a, b := 0, s.tempos.len
    for a < b {
        mid := (a + b) / 2
        if s.tempos[mid].at <= at {
            a = mid + 1
        } else {
            b = mid
        }
    }
    if a == 0 || s.tempos[a - 1].micros <= 0 {
        return at * 2
    }
    t := s.tempos[a - 1]
    return beat(s, t) + (at - t.at) * 1000000 / f64(t.micros)
}

pub fun time_at_quarter(s: &Score, quarter: f64) -> f64 {
    a, b := 0, s.tempos.len
    for a < b {
        mid := (a + b) / 2
        if beat(s, s.tempos[mid]) <= quarter {
            a = mid + 1
        } else {
            b = mid
        }
    }
    if a == 0 || s.tempos[a - 1].micros <= 0 {
        return quarter * 0.5
    }
    t := s.tempos[a - 1]
    return t.at + (quarter - beat(s, t)) * f64(t.micros) / 1000000
}

pub fun quarters_at_tick(s: &Score, tick: i64) -> f64 {
    if s.ppq > 0 {
        return f64(tick) / f64(s.ppq)
    }
    return s.ticks_per_second > 0 ? quarters_at(s, f64(tick) / s.ticks_per_second) : 0
}
