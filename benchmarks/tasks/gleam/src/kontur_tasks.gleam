import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/io

const n = 100_000

@external(erlang, "erlang", "monotonic_time")
fn now(unit: Unit) -> Int

type Unit {
  Nanosecond
}

fn send_all(i: Int, out: Subject(Int)) -> Nil {
  case i == n {
    True -> Nil
    False -> {
      let _ = process.spawn_unlinked(fn() { process.send(out, i % 7) })
      send_all(i + 1, out)
    }
  }
}

fn collect(left: Int, out: Subject(Int), sum: Int) -> Int {
  case left {
    0 -> sum
    _ -> collect(left - 1, out, sum + process.receive_forever(out))
  }
}

fn fanout() -> Int {
  let out = process.new_subject()
  send_all(0, out)
  collect(n, out, 0)
}

fn pong(left: Int, request: Subject(Int), reply: Subject(Int)) -> Nil {
  case left {
    0 -> Nil
    _ -> {
      process.send(reply, process.receive_forever(request) + 1)
      pong(left - 1, request, reply)
    }
  }
}

fn ping(
  left: Int,
  request: Subject(Int),
  reply: Subject(Int),
  value: Int,
) -> Int {
  case left {
    0 -> value
    _ -> {
      process.send(request, value)
      ping(left - 1, request, reply, process.receive_forever(reply))
    }
  }
}

fn pingpong() -> Int {
  let result = process.new_subject()
  let _ =
    process.spawn_unlinked(fn() {
      let reply = process.new_subject()
      let ready = process.new_subject()
      let _ =
        process.spawn_unlinked(fn() {
          let request = process.new_subject()
          process.send(ready, request)
          pong(n, request, reply)
        })
      let request = process.receive_forever(ready)
      process.send(result, ping(n, request, reply, 0))
    })
  process.receive_forever(result)
}

fn measure(name: String, round: Int, run: fn() -> Int, expected: Int) -> Nil {
  let start = now(Nanosecond)
  let value = run()
  let elapsed = now(Nanosecond) - start
  let assert True = value == expected
  io.println(
    name
    <> " "
    <> int.to_string(round)
    <> " "
    <> int.to_string(elapsed)
    <> " "
    <> int.to_string(value),
  )
}

fn repeat(round: Int) -> Nil {
  case round {
    5 -> Nil
    _ -> {
      measure("fanout", round, fanout, 299_995)
      measure("pingpong", round, pingpong, n)
      repeat(round + 1)
    }
  }
}

pub fn main() -> Nil {
  repeat(0)
}
