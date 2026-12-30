// Use a separate local RPC endpoint for read-only access to diagnostic metadata.
// Use an SSH tunnel for remote connections. Authentication does not encrypt traffic.
package dbadmin

import (
    "std:db"
    "std:rpc"
    "std:net"
    "std:crypto"
    "std:binary"
    "std:os"
)

const max_info = 1048576
const deadline = 3.0

pub struct Server {
    monitor: db.Monitor
    enabled: bool
    listener: net.Listener
    key_file: string
}

pub fun keygen(path: &string) -> void or string {
    when build.os == "linux" || build.os == "macos" || build.os == "android" || build.os == "ios" {
        os.write_atomic(path, crypto.random(32), durable: true, replace_existing: false)?
        _ = key(path)?
        return ok
    } else {
        return fail "dbadmin: private key files are not supported on this platform"
    }
}

fun key(path: &string) -> string or string {
    bytes := os.read_secret(path)?
    if bytes.len != 32 {
        return fail "dbadmin: expected a 32-byte key file"
    }
    return ok bytes
}

pub fun listen(config: &db.Admin, monitor: db.Monitor) -> Server or string {
    if !config.enabled {
        return ok Server{}
    }
    if config.port < 0 || config.port > 65535 {
        return fail "dbadmin: invalid port"
    }
    _ = key(config.key_file)?
    _ = db.snapshot(&monitor)?
    listener := rpc.listen("127.0.0.1:{config.port}")?
    return ok Server{enabled: true, listener: listener, monitor: monitor, key_file: config.key_file.clone()}
}

pub fun port(server: &Server) -> int {
    return server.enabled ? rpc.port(server.listener) : 0
}

pub fun close(server: &Server) {
    if server.enabled {
        rpc.close(server.listener)
    }
}

// Use distinct MAC purposes and a random 32-byte challenge from each peer.
// Authenticate the exact response bytes that the decoder will receive.
fun tag(secret, purpose, challenge, nonce, data: &string) -> string {
    message: string
    message.reserve(purpose.len + 64 + data.len)
    message.push(purpose)
    message.push(challenge)
    message.push(nonce)
    message.push(data)
    return crypto.hmac_sha256(secret, &message)
}

fun reply_once(conn: net.Conn, monitor: db.Monitor, secret: string) -> void or string {
    challenge := crypto.random(32)
    rpc.send(conn, &challenge)?
    call := rpc.receive(conn, max_bytes: 65)?
    proof := &rpc.payload(&call)
    if call.operation != 1 || proof.len != 64 {
        return fail "dbadmin: invalid request"
    }
    nonce := &proof[..32]
    expected := tag(&secret, "kontur-db/info/request/v1", &challenge, nonce, "")
    if !crypto.equal_tags(proof[32..], &expected) {
        _ = rpc.reject(call, "dbadmin: authentication failed")
        return fail "dbadmin: authentication failed"
    }
    info := db.snapshot(&monitor)?
    data := binary.encode(info)
    if data.len > max_info {
        return fail "dbadmin: metadata too large"
    }
    signature := tag(&secret, "kontur-db/info/response/v1", &challenge, nonce, &data)
    signature.push(data)
    return rpc.reply_bytes(call, &signature)
}

// Handle one client at a time with one request per connection and a bounded wait.
pub fun serve_one(server: Server) -> void or string {
    if !server.enabled {
        return fail "dbadmin: disabled"
    }
    conn := rpc.accept(server.listener)?
    defer rpc.close(conn)
    secret := key(server.key_file)?
    if !net.set_limits(conn, 4096, max_info + 128) {
        return fail "dbadmin: connection closed"
    }
    group(timeout: deadline) {
        task reply_once(conn, server.monitor.take(), secret)
    }?
    return ok
}

pub fun serve(server: Server) -> void or string {
    if !server.enabled {
        return ok
    }
    for !task.stopping() && net.state(server.listener) == net.State.Open {
        _ = serve_one(server.clone())
    }
    return ok
}

fun fetch(port_number: int, secret: string, out: &chan[db.Info]) -> void or string {
    conn := rpc.dial("127.0.0.1:{port_number}")?
    defer rpc.close(conn)
    if !net.set_limits(conn, max_info + 128, 4096) {
        return fail "dbadmin: connection closed"
    }
    challenge: string = rpc.recv(conn, max_bytes: 33, max_alloc: 32)?
    if challenge.len != 32 {
        return fail "dbadmin: invalid challenge"
    }
    nonce := crypto.random(32)
    proof := nonce.clone()
    proof.push(tag(&secret, "kontur-db/info/request/v1", &challenge, &nonce, ""))
    // Authenticate the response before printing any text from the peer.
    reply := rpc.request_bytes(conn, 1, &proof, max_bytes: max_info + 33) or return fail "dbadmin: authentication or transport failed"
    if reply.len < 32 {
        return fail "dbadmin: invalid response"
    }
    data := &reply[32..]
    expected := tag(&secret, "kontur-db/info/response/v1", &challenge, &nonce, data)
    if !crypto.equal_tags(reply[..32], &expected) {
        return fail "dbadmin: authentication failed"
    }
    info: db.Info
    binary.decode(data, *info, max_alloc: max_info * 3)?
    out.send(info)
    return ok
}

pub fun info(port_number: int, key_file: &string) -> db.Info or string {
    if port_number < 1 || port_number > 65535 {
        return fail "dbadmin: invalid port"
    }
    secret := key(key_file)?
    out := chan[db.Info](1)
    group(timeout: deadline) {
        task fetch(port_number, secret, &out)
    }?
    result := out.recv() or return fail "dbadmin: missing reply"
    return ok result
}
