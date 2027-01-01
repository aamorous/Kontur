// не для: web, windows
import "std:net"

struct Owned {
    count: atomic[int]
    live: bool
}

@drop
fun release(value: *Owned) {
    if value.live {
        value.count.add(1)
    }
}

fun pending_copy(out: &chan[net.Listener], listener: &net.Listener, started: &chan[int]) {
    started.send(1)
    out.send(listener)
}

fun pending_move(out: &chan[Owned], count: &atomic[int], started: &chan[int]) {
    value := Owned{count: count.clone(), live: true}
    started.send(1)
    out.send(value)
}

fun pending_text(out: &chan[string], started: &chan[int], value: int) {
    text := "payload {value} held while the task is suspended"
    started.send(1)
    out.send(text)
}

@test fun cancelled_send_releases_its_owned_text() {
    out := chan[string](0)
    started := chan[int](1)
    _ = group(timeout: 0.05) {
        task pending_text(&out, &started, 7)
        _ = started.recv()
    }
}

@test fun cancelled_send_releases_its_copy() -> void or string {
    out := chan[net.Listener](0)
    started := chan[int](1)
    port: int
    {
        listener := net.listen("127.0.0.1:0")?
        port = net.port(listener)
        _ = group(timeout: 0.05) {
            task pending_copy(&out, listener, &started)
            _ = started.recv()
        }
        assert(net.state(listener) == net.State.Open)
    }
    replacement := net.listen("127.0.0.1:{port}")?
    assert(net.port(replacement) == port)
    return ok
}

@test fun cancelled_send_releases_its_moved_value_once() {
    out := chan[Owned](0)
    count := atomic[int](0)
    started := chan[int](1)
    _ = group(timeout: 0.05) {
        task pending_move(&out, &count, &started)
        _ = started.recv()
    }
    assert(count.load() == 1)
}

@test fun successful_send_keeps_the_value_owned_by_the_receiver() {
    out := chan[Owned](0)
    count := atomic[int](0)
    started := chan[int](1)
    {
        group(timeout: 3.0) {
            task pending_move(&out, &count, &started)
            if held := out.recv() {
                assert(count.load() == 0)
            } else {
                assert(false)
            }
        }
    }
    assert(count.load() == 1)
}
