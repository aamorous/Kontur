import (
    "std:db"
    "std:fmt"
    "std:net"
    "std:rpc"
)

struct Player {
    id: int
    name: string
    score: int
}

struct Game {
    players: db.Table[Player]
}

struct Top {
    limit: int
}

fun rpc_code(query: &Top) -> u8 = 1

fun serve(listener: net.Listener, game: Game) -> void or string {
    conn := rpc.accept(listener)?
    defer rpc.close(conn)

    call := rpc.receive(conn, max_bytes: 64)?
    query: Top = rpc.decode(&call)?
    if query.limit < 1 || query.limit > 100 {
        return rpc.reject(call, "Limit must be between 1 and 100")
    }

    rows := game.players
        .order_by_desc(p -> p.score)
        .limit(query.limit)
        .all()?
    return rpc.reply(call, &rows)
}

fun show_top(address: string) -> void or string {
    conn := rpc.dial(&address)?
    defer rpc.close(conn)

    top: list[Player] = rpc.request(conn, Top{limit: 3})?
    for i, player in &top {
        fmt.println("{i + 1}. {player.name} — {player.score}")
    }
    return ok
}

fun main() -> void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    defer {
        _ = game.close()
    }
    players: list[Player] = {
        {
            id: 1, name: "Lena", score: 1200
        },
        {
            id: 2, name: "Pavel", score: 1600
        },
        {
            id: 3, name: "Ada", score: 700
        },
        {
            id: 4, name: "Ivan", score: 400
        }
    }
    game.players
        .index(p -> p.score)?
    game.players.insert_all(&players)?

    listener := rpc.listen("127.0.0.1:0")?
    defer rpc.close(listener)
    address := "127.0.0.1:{rpc.port(listener)}"
    return group(timeout: 5.0) {
        task serve(listener, game.clone())
        task show_top(address)
    }
}
