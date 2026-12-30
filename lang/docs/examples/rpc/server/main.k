import (
    "std:rpc"
    "std:fmt"
    "std:crypto"
    "../protocol"
)

fun handle(call: rpc.Call, users: *map[u32, string]) -> void or string {
    switch call.operation {
    case protocol.get_user:
        query: protocol.GetUser = rpc.decode(&call)?
        if name := &users.get(query.id) {
            rpc.reply(call, protocol.User{id: query.id, name: name.clone()})?
        } else {
            rpc.reject(call, "пользователь не найден")?
        }
    case protocol.delete_user:
        query: protocol.DeleteUser = rpc.decode(&call)?
        removed := users.remove(query.id)
        rpc.reply(call, removed != none)?
    case protocol.hash_blob:
        digest := crypto.sha256(rpc.payload(&call))
        rpc.reply_bytes(call, &digest)?
    default:
        rpc.reject(call, "неизвестная операция")?
    }
    return ok
}

fun main(args: list[string]) -> void or string {
    address := args.len > 1 ? args[1].clone() : "127.0.0.1:7000".clone()
    listener := rpc.listen(&address)?
    defer rpc.close(listener)
    fmt.println("TCP {rpc.port(listener)}")
    users: map[u32, string]
    users[42] = "Кира"
    for {
        conn := rpc.accept(listener)?
        defer rpc.close(conn)
        for rpc.is_open(conn) {
            call := rpc.receive(conn) or break
            switch message in handle(call, *users) {
            case ok:
            case fail:
                fmt.println(message)
                break
            }
        }
    }
}
