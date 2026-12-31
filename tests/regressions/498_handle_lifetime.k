// не для: web, windows
import (
    "std:net"
    "std:rpc"
    "std:http"
    "std:ws"
    "std:time"
)

fun fail_now() -> void or string {
    return fail "expected"
}

fun stop_listening(port: *int) -> void or string {
    listener := rpc.listen("127.0.0.1:0")?
    port = rpc.port(listener)
    fail_now()?
    return ok
}

@test fun last_listener_releases_the_port() -> void or string {
    port: int
    _ = stop_listening(*port)
    assert(port > 0)
    address := "127.0.0.1:{port}"
    {
        http_server := http.listen(&address)?
        assert(http.port(&http_server) == port)
    }
    {
        ws_server := ws.listen(&address)?
        assert(ws.port(&ws_server) == port)
    }
    holders: list[net.Listener]
    {
        listener := rpc.listen(&address)?
        holders.push(listener)
        assert(holders[0] == listener)
    }
    assert(net.state(holders[0]) == net.State.Open)
    {
        other := rpc.listen("127.0.0.1:0")?
        assert(holders[0] != other)
    }
    holders.clear()
    again := rpc.listen(&address)?
    assert(rpc.port(again) == port)
    return ok
}

fun send_then_drop(listener: net.Listener) -> void or string {
    peer := rpc.accept(listener)?
    rpc.send(peer, "hello")?
    return ok
}

@test fun queued_reply_survives_scope_exit() -> void or string {
    listener := rpc.listen("127.0.0.1:0")?
    client := rpc.dial("127.0.0.1:{rpc.port(listener)}")?
    group(timeout: 3.0) {
        task send_then_drop(listener)
    }?
    assert(net.state(listener) == net.State.Open)
    reply: string = rpc.recv(client)?
    assert(reply == "hello")
    started := time.now()
    for net.state(client) == net.State.Open && time.since(started) < 2.0 {
        _ = net.recv(client)
        net.wait_for(client, 0.01)
    }
    assert(!rpc.is_open(client))
    return ok
}

@test fun channels_and_explicit_close() -> void or string {
    out := chan[net.Listener](1)
    port: int
    {
        listener := net.listen("127.0.0.1:0")?
        port = net.port(listener)
        out.send(listener)
    }
    held := out.recv() or return fail "missing listener"
    assert(net.port(held) == port)
    another := held
    net.close(held)
    assert(net.state(another) == net.State.Closed)
    net.close(another)
    replacement := net.listen("127.0.0.1:{port}")?
    another = net.empty_listener()
    held = net.empty_listener()
    assert(net.port(replacement) == port)
    return ok
}

@test fun dropping_an_alias_does_not_close_udp() -> void or string {
    aliases: list[net.Udp]
    {
        socket := net.udp("127.0.0.1:0")?
        aliases.push(socket)
        assert(socket == aliases[0])
    }
    port := net.port(aliases[0])
    assert(port > 0)
    assert(net.send_to(aliases[0], "127.0.0.1:{port}", "ping"))
    return ok
}

fun select_one(out: &chan[net.Listener], listener: &net.Listener) -> bool {
    select {
    case out.send(listener):
        return true
    default:
        return false
    }
}

fun select_two(out: &chan[net.Listener], listener: &net.Listener) {
    select {
    case out.send(listener):
        return
    case out.send(listener):
        return
    }
}

@test fun selected_send_keeps_the_borrowed_owner_alive() -> void or string {
    out := chan[net.Listener](1)
    port: int
    {
        listener := net.listen("127.0.0.1:0")?
        port = net.port(listener)
        assert(select_one(&out, listener))
        peer := out.recv() or return fail "missing selected listener"
        assert(peer == listener)
        assert(net.state(listener) == net.State.Open)
    }
    replacement := net.listen("127.0.0.1:{port}")?
    assert(net.port(replacement) == port)
    return ok
}

@test fun unselected_sends_release_their_copies_on_return() -> void or string {
    ready := chan[net.Listener](1)
    blocked := chan[net.Listener](0)
    port: int
    {
        listener := net.listen("127.0.0.1:0")?
        port = net.port(listener)
        for i in 0..32 {
            assert(!select_one(&blocked, listener))
            select_two(&ready, listener)
            peer := ready.recv() or return fail "missing selected listener"
            assert(peer == listener)
            assert(net.state(listener) == net.State.Open)
        }
    }
    replacement := net.listen("127.0.0.1:{port}")?
    assert(net.port(replacement) == port)
    return ok
}

fun pending_send(out: &chan[net.Listener], listener: &net.Listener, started: &chan[int]) {
    started.send(1)
    select {
    case out.send(listener):
    }
}

@test fun cancelled_select_releases_the_pending_copy() -> void or string {
    out := chan[net.Listener](0)
    started := chan[int](1)
    port: int
    {
        listener := net.listen("127.0.0.1:0")?
        port = net.port(listener)
        _ = group(timeout: 0.05) {
            task pending_send(&out, listener, &started)
            _ = started.recv()
        }
        assert(net.state(listener) == net.State.Open)
    }
    replacement := net.listen("127.0.0.1:{port}")?
    assert(net.port(replacement) == port)
    return ok
}
