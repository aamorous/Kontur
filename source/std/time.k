// std:time — замерить время, подождать, узнать дату.
//   t := time.now() ... fmt.println("{time.since(t):.3} с")
package time

// Момент для замеров: наносекунды от какого-то начала (не дата; назад не идёт).
pub fun now() -> i64 {
    return k_time_ns()
}

// Сколько секунд прошло с момента t (t := time.now()).
pub fun since(t: i64) -> f64 {
    return f64(k_time_ns() - t) / 1e9
}

// Подождать столько секунд (0.5 — полсекунды).
pub fun sleep(seconds: f64) {
    k_time_sleep_ns(i64(seconds * 1e9))
}

// Секунды с 1 января 1970 года (UTC): для даты и для начального зерна rand.
pub fun unix() -> i64 {
    return k_time_unix()
}

@safe extern fun k_time_ns() -> i64

@safe extern fun k_time_sleep_ns(ns: i64)

@safe extern fun k_time_unix() -> i64
