// std:time measures elapsed time, suspends execution and reads the clock.
//   t := time.now()  // Later, fmt.println("{time.since(t):.3} s")
package time

// Monotonic time in nanoseconds from an unspecified origin. Use for measuring durations.
pub fun now() -> i64 {
    return k_time_ns()
}

// Seconds elapsed since a call to time.now().
pub fun since(t: i64) -> f64 {
    return f64(k_time_ns() - t) / 1e9
}

// Sleep for the given number of seconds, e.g. 0.5 for half a second.
pub fun sleep(seconds: f64) {
    k_time_sleep_ns(i64(seconds * 1e9))
}

// Seconds since January 1, 1970 UTC. Useful for dates and initial random seeds.
pub fun unix() -> i64 {
    return k_time_unix()
}

@safe extern fun k_time_ns() -> i64

@safe extern fun k_time_sleep_ns(ns: i64)

@safe extern fun k_time_unix() -> i64
