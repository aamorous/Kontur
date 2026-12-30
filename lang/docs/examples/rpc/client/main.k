import (
    "std:rpc"
    "std:fmt"
    "std:crypto"
    "../protocol"
)

fun main(args: list[string]) -> void or string {
    address := args.len > 1 ? args[1].clone() : "127.0.0.1:7000".clone()
    conn := rpc.dial(&address)?
    defer rpc.close(conn)
    user: protocol.User = rpc.request(conn, protocol.GetUser{id: 42})?
    fmt.println("{user.id} {user.name}")
    blob := "a\x00b\xff"
    digest := rpc.request_bytes(conn, protocol.hash_blob, blob, max_bytes: 33)?
    assert(digest == crypto.sha256(blob))
    fmt.println("SHA-256 {crypto.hex(&digest)}")
    removed: bool = rpc.request(conn, protocol.DeleteUser{id: 42})?
    fmt.println("Removed: {removed}")
    return ok
}
