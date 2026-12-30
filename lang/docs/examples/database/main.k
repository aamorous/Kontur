// Учебный сервис. RPC отдаёт только публичную часть рейтинга на loopback.
import (
    "std:db"
    "std:dbadmin"
    "std:fmt"
    "std:net"
    "std:os"
    "std:rpc"
    "std:time"
)

const address = "127.0.0.1:19080"

struct Player {
    id: int
    name: string
    score: int
    coins: int
}

struct Game {
    players: db.Table[Player]
}

fun transfer(game: &Game, from, to, amount: int) -> void or string {
    if amount <= 0 || from == to {
        return fail "Неверная сумма или получатель"
    }
    return game
        .transaction(tx -> {
            sender := tx.players.get(from)?
            recipient := tx.players.get(to)?
            if sender.coins < amount || recipient.coins > 9223372036854775807 - amount {
                return fail "Нельзя провести перевод"
            }
            tx.players
                .update(from, p -> p.coins -= amount)?
            tx.players
                .update(to, p -> p.coins += amount)?
        })
}

fun prepare(game: &Game) -> void or string {
    game.players
        .index(p -> p.score)?
    if game.players.count()? == 0 {
        players: list[Player] = {
            {
                id: 1, name: "Аня", score: 1250, coins: 500
            },
            {
                id: 2, name: "Илья", score: 1760, coins: 30
            },
            {
                id: 3, name: "Оля", score: 1250, coins: 70
            }
        }
        game.players.insert_all(&players)?
        transfer(game, 1, 2, 100)?
    }
    return ok
}

struct Top {
    limit: int
}

struct PublicScore {
    name: string
    score: int
}

fun rpc_code(request: &Top) -> u8 = 1

fun leaders(game: &Game, limit: int) -> list[PublicScore] or string {
    best := game.players
        .order_by_desc(p -> p.score)
        .limit(limit)
        .all()?
    return ok best
        .map(p -> PublicScore{name: p.name.clone(), score: p.score})
}

fun print_top(rows: &list[PublicScore]) {
    for i, player in &rows {
        fmt.println("{i + 1}. {player.name}  {player.score}")
    }
}

fun serve_client(conn: net.Conn, game: Game) -> void or string {
    defer rpc.close(conn)
    if !net.set_limits(conn, 4096, 65536) {
        return fail "Не удалось задать ограничения RPC"
    }
    for i in 0..1024 {
        call := rpc.receive(conn, max_bytes: 64)?
        if call.operation != 1 {
            return rpc.reject(call, "Неизвестная операция")
        }
        request: Top = rpc.decode(&call, max_alloc: 32)?
        if request.limit < 1 || request.limit > 100 {
            return rpc.reject(call, "Запросите от 1 до 100 мест")
        }
        rows := leaders(&game, request.limit)?
        rpc.reply(call, &rows)?
    }
    return ok
}

fun worker(queue: &chan[net.Conn], game: Game) -> void or string {
    for {
        conn := queue.recv() or break
        if os.stopping() {
            rpc.close(conn)
            continue
        }
        // Срок на всё соединение. Ошибки одного клиента не останавливают остальных.
        _ = group(timeout: 5.0) {
            task serve_client(conn, game.clone())
        }
    }
    return ok
}

fun accept_clients(listener: net.Listener, queue: &chan[net.Conn]) -> void or string {
    defer queue.close()
    for !task.stopping() && !os.stopping() {
        conn := rpc.accept(listener) or break
        select {
        case queue.send(conn):
        default:
            rpc.close(conn)
        }
    }
    if !os.stopping() && !task.stopping() {
        return fail "Сервер завершил приём соединений"
    }
    return ok
}

fun stop_server(listener: net.Listener, admin: dbadmin.Server) -> void or string {
    for !os.stopping() && !task.stopping() {
        time.sleep(0.05)
    }
    rpc.close(listener)
    dbadmin.close(&admin)
    return ok
}

fun serve(game: &Game, settings: &db.Config) -> void or string {
    listener := rpc.listen(address)?
    defer rpc.close(listener)
    admin := dbadmin.listen(settings.admin, game.monitor()?)?
    defer dbadmin.close(&admin)
    queue := chan[net.Conn](32)
    fmt.println("RPC {address}")
    if settings.admin.enabled {
        fmt.println("Метаданные 127.0.0.1:{dbadmin.port(&admin)}")
    }
    group {
        task stop_server(listener, admin.clone())
        task dbadmin.serve(admin.clone())
        task accept_clients(listener, &queue)
        for i in 0..8 {
            task worker(&queue, game.clone())
        }
    }?
    return ok
}

fun client() -> void or string {
    conn := rpc.dial(address)?
    defer rpc.close(conn)
    rows: list[PublicScore] = rpc.request(conn, Top{limit: 10}, max_bytes: 65536, max_alloc: 131072)?
    print_top(&rows)
    return ok
}

fun main(args: list[string]) -> void or string {
    if args.len == 2 && args[1] == "top" {
        return group(timeout: 5.0) {
            task client()
        }
    }
    settings := db.Config{storage: db.Storage.Memory}
    if args.len > 1 {
        if args.len != 3 || (args[1] != "demo" && args[1] != "serve") {
            return fail "Пример запуска — game demo game.conf, game serve game.conf или game top"
        }
        settings = db.read_config(args[2])?
    }
    game: Game = db.open(&settings)?
    defer {
        _ = game.close()
    }
    prepare(&game)?
    if args.len > 1 && args[1] == "serve" {
        serve(&game, &settings)?
    } else {
        print_top(leaders(&game, 10)?)
        player := game.players.get(1)?
        rank := game.players
            .order_by_desc(p -> p.score)
            .rank(1)?
        fmt.println("{player.name}  ·  монет {player.coins}  ·  место {rank}")
    }
    return ok
}

// Вывод:
// 1. Илья  1760
// 2. Аня  1250
// 3. Оля  1250
// Аня  ·  монет 400  ·  место 2
