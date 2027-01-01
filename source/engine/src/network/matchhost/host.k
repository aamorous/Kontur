// Authoritative six-player matches. Callbacks own gameplay and snapshots.
// One scheduler owns the connection list, including disconnects and re-entry.
package matchhost

import "std:ws"
import "std:serverops"
import "std:time"
import "std:fmt"
import "std:math"
import "std:binary"
import storage "std:db"
import "std:os"
import "arena"

pub struct Rules {
    pub game, maps, port: int
    pub name: string
    pub start: fun(int, &arena.Roster)
    pub tick: fun(int, &arena.Pad[6], int) -> arena.Result
    pub snapshot: fun(int) -> string
    pub team_snapshot: (fun(int, int) -> string)?
    pub directed_edges: int
    pub validate_build: (fun(int) -> bool)?
    pub collections, parties: bool
    pub revision: int
}

struct Peer {
    socket: ws.Socket
    player: arena.Profile
    connected, seen, window, queued, reported, last_board, rejected: i64
    requests, room, seat, map_id, hero: int
    build, costume: int
    ranked, drop: bool
    member: Membership
    party_requests: int
}

struct Room {
    key: string
    roster: arena.Roster
    pads: arena.Pad[6]
    last_input, disconnected, last_chat: i64[6]
    previous_kills, previous_deaths, bot_kills, bot_deaths: int[6]
    collections: bool
    ratings: int[6]
    left: bool[6]
    ticks, online: int
    party_code, captain: int
}

struct Host {
    db: Database
    rules: Rules
    peers: list[Peer]
    rooms: Room[24]
    party_revision: int
}

fun send(p: *Peer, event: &arena.Event) {
    if !ws.send_binary(*p.socket, binary.encode_compact(event)) {
        p.drop = true
    }
}

fun deny(p: *Peer, why: &string) {
    send(*p, {kind: arena.Notice.Denied, data: why.clone()})
}

fun attach(p: *Peer, rooms: *Room[24], index, seat: int) {
    p.room = index + 1
    p.seat = seat
    p.queued = 0
    rooms[index].online |= 1 << seat
    rooms[index].disconnected[seat] = 0
    rooms[index].pads[seat] = {}
    send(*p, {kind: arena.Notice.Begin, slot: seat, seconds: rooms[index].party_code == 0 ? 0 : arena.FRIENDLY_MATCH, ranked: rooms[index].roster.ranked, count: arena.players_in(rooms[index].roster), data: binary.encode_compact(rooms[index].roster)})
}

fun detach(rooms: *Room[24], p: *Peer, left: bool) {
    p.queued = 0
    if p.room == 0 {
        return
    }
    index, seat := p.room - 1, p.seat
    rooms[index].online &= ~(1 << seat)
    rooms[index].pads[seat] = {}
    rooms[index].disconnected[seat] = time.now()
    rooms[index].left[seat] = left
    p.room = 0
}

fun expired(room: &Room, slot: int, now: i64) -> bool {
    then := room.disconnected[slot]
    return room.left[slot] || then > 0 && now - then >= i64(arena.RESERVE_SECONDS) * 1000000000
}

// Take the login decision once, before the Account notice. A frame
// received after the deadline cannot overtake the next room tick.
fun reservation(rooms: &Room[24], id: int, now: i64) -> (int, int) {
    for i, room in &rooms {
        if room.key == "" {
            continue
        }
        for j in 0..arena.SEATS {
            if id > 0 && room.roster.players[j].id == id && !expired(room, j, now) {
                return i, j
            }
        }
    }
    return -1, -1
}

fun login(h: *Host, index: int, token: &string) -> void or string {
    if h.peers[index].player.id > 0 {
        h.peers[index].drop = true
        return ok
    }
    player: arena.Profile
    issued: string
    if token == "" {
        player, issued = register(*h.db)?
    } else {
        player = account(*h.db, token)?
        if player.id == 0 {
            send(*h.peers[index], {kind: arena.Notice.Expired})
            return ok
        }
    }
    for j in 0..h.peers.len {
        if j != index && h.peers[j].player.id == player.id {
            // A reconnect may overtake the previous device's close frame.
            exit_party(*h, j)
            detach(*h.rooms, *h.peers[j], false)
            h.peers[j].drop = true
        }
    }
    h.peers[index].player = player
    room, seat := reservation(h.rooms, player.id, time.now())
    send(*h.peers[index], {kind: arena.Notice.Account, profile: player, data: issued, count: h.rules.parties ? arena.PARTY_SUPPORT : 0, ack: room >= 0 ? arena.RESUMING : 0})
    if h.rules.collections {
        report(*h.peers[index], collection(*h.db, player.id)?)
    }
    if room >= 0 {
        attach(*h.peers[index], *h.rooms, room, seat)
    }
    return ok
}

fun request(h: *Host, index: int, req: &arena.Request) -> void or string {
    if req.version != arena.protocol(h.rules.revision) || req.game != h.rules.game {
        send(*h.peers[index], {kind: arena.Notice.Denied, ack: arena.VERSION_DENIED, data: "Несовместимая версия игры"})
        // The transport queues sends. Let the rejection leave the queue
        // before closing an unauthenticated connection. Never log it in.
        if h.peers[index].player.id == 0 && !h.peers[index].drop {
            h.peers[index].rejected = time.now()
        }
        h.peers[index].drop = true
        return ok
    }
    if req.action == arena.Action.Login {
        return login(*h, index, req.token)
    }
    if h.peers[index].player.id == 0 {
        h.peers[index].drop = true
        return ok
    }
    if req.action == arena.Action.Party {
        return party_request(*h, index, req)
    }
    if h.peers[index].member.code > 0 && req.action != arena.Action.Ping {
        if req.action == arena.Action.Leave || req.action == arena.Action.Cancel {
            exit_party(*h, index)
            send(*h.peers[index], {kind: arena.Notice.Lobby})
        } else if req.action != arena.Action.Control {
            deny(*h.peers[index], "Сначала выйдите из комнаты")
        }
        return ok
    }
    if req.action == arena.Action.Chat {
        chat(*h, index, req.data)
        return ok
    }
    if h.rules.collections {
        if req.action == arena.Action.Equip {
            deny(*h.peers[index], "Выберите облик для своего класса")
            return ok
        }
        if req.action == arena.Action.Chest || req.action == arena.Action.Acquire || req.action == arena.Action.Wear {
            return purchase(*h.db, *h.peers[index], req)
        }
    }
    if req.action == arena.Action.Join && h.peers[index].room == 0 && h.peers[index].queued == 0 {
        if accepts := h.rules.validate_build {
            if !accepts(req.build) {
                deny(*h.peers[index], "Проверьте снаряжение")
                return ok
            }
            h.peers[index].build = req.build
        }
        if h.rules.collections && req.hero >= 0 && req.hero < 3 {
            c := collection(*h.db, h.peers[index].player.id)?
            h.peers[index].costume = arena.costume(c, req.hero)
        }
    }
    return handle(*h.peers[index], *h.db, *h.rooms, h.rules.maps, h.rules.directed_edges, req)
}

fun handle(p: *Peer, db: *Database, rooms: *Room[24], maps, directed_edges: int, req: &arena.Request) -> void or string {
    switch req.action {
    case Join:
        if p.room > 0 || p.queued > 0 {
            return ok
        }
        if req.map_id < 0 || req.map_id >= maps || req.hero < 0 || req.hero > 2 {
            deny(*p, "Проверьте карту и героя")
            return ok
        }
        p.map_id, p.hero, p.ranked = req.map_id, req.hero, req.ranked
        p.queued = time.now()
        p.reported = 0
    case Cancel:
        if p.room == 0 {
            p.queued = 0
            send(*p, {kind: arena.Notice.Lobby})
        }
    case Leave:
        detach(*rooms, *p, true)
        send(*p, {kind: arena.Notice.Lobby})
    case Control:
        if p.room == 0 || !arena.valid(req.pad) {
            return ok
        }
        i, j := p.room - 1, p.seat
        old := rooms[i].pads[j]
        if req.pad.seq > old.seq {
            rooms[i].pads[j] = arena.merge_pad(old, req.pad, directed_edges)
            rooms[i].last_input[j] = time.now()
        }
    case Equip:
        if p.room == 0 && p.queued == 0 && equip(*db, *p.player, req.skin)? {
            send(*p, {kind: arena.Notice.Account, profile: p.player})
        } else {
            deny(*p, "Этот облик пока недоступен")
        }
    case Board:
        if p.last_board == 0 || time.since(p.last_board) > 0.6 {
            p.last_board = time.now()
            send(*p, {kind: arena.Notice.Board, data: board(*db)?})
        }
    case Ping:
        send(*p, {kind: arena.Notice.Pong, ack: req.pad.seq})
    default:
        p.drop = true
    }
    return ok
}

fun receive(h: *Host, server: *ws.Server) -> int or string {
    messages := 0
    incoming := ws.poll(*server)
    for {
        socket := incoming.pop() or break
        if h.peers.len < 192 {
            now := time.now()
            h.peers.push({socket: socket, connected: now, seen: now, window: now})
        }
    }
    i := 0
    for i < h.peers.len {
        if time.since(h.peers[i].window) >= 1 {
            h.peers[i].window = time.now()
            h.peers[i].requests, h.peers[i].party_requests = 0, 0
        }
        for m in &ws.receive(*h.peers[i].socket) {
            messages += 1
            h.peers[i].seen = time.now()
            h.peers[i].requests += 1
            if h.peers[i].drop || h.peers[i].requests > 120 || !m.binary || m.text.len > 512 {
                h.peers[i].drop = true
                break
            }
            req: arena.Request
            switch binary.decode_compact(m.text, *req, max_alloc: 1024) {
            case ok:
                request(*h, i, &req)?
            case fail:
                h.peers[i].drop = true
            }
        }
        if h.peers[i].rejected != 0 && ws.state(*h.peers[i].socket) == ws.State.Open {
            elapsed := time.since(h.peers[i].rejected)
            if elapsed < 0.033 || (elapsed < 0.35 && ws.buffered(*h.peers[i].socket) > 0) {
                i += 1
                continue
            }
        }
        expired := (h.peers[i].player.id == 0 && time.since(h.peers[i].connected) > 8) || time.since(h.peers[i].seen) > 18
        if expired || h.peers[i].drop || ws.state(*h.peers[i].socket) != ws.State.Open {
            exit_party(*h, i)
            detach(*h.rooms, *h.peers[i], false)
            ws.close(*h.peers[i].socket)
            _ = h.peers.swap_remove(i)
        } else {
            i += 1
        }
    }
    return ok messages
}

fun run_room(h: *Host, i: int) -> void or string {
    now := time.now()
    for j in 0..6 {
        if h.rooms[i].last_input[j] != 0 && time.since(h.rooms[i].last_input[j]) > 0.28 {
            h.rooms[i].pads[j].x, h.rooms[i].pads[j].y = 0, 0
            h.rooms[i].pads[j].held = 0
        }
        h.rooms[i].left[j] = expired(h.rooms[i], j, now)
    }
    if h.rooms[i].online == 0 && !h.rooms[i].roster.ranked {
        keep := false
        for j in 0..6 {
            keep = keep || (h.rooms[i].roster.players[j].id != 0 && !h.rooms[i].left[j])
        }
        if !keep {
            h.rooms[i] = {}
            return ok
        }
    }
    result := h.rules.tick(i, h.rooms[i].pads, h.rooms[i].online)
    credit(*h.rooms[i], result)
    h.rooms[i].ticks += 1
    for j in 0..6 {
        h.rooms[i].pads[j].edge = 0
    }
    if !result.finished && h.rooms[i].ticks % 2 == 0 {
        return ok
    }
    grants: int[6]
    friendly := h.rooms[i].party_code != 0
    if result.finished && !friendly {
        for seat in 0..arena.SEATS {
            if (result.inactive & (1 << seat)) != 0 {
                h.rooms[i].left[seat] = true
            }
        }
        grants = finish(*h.db, h.rooms[i], result)?
    }
    data: string[2]
    if render := h.rules.team_snapshot {
        for team in 0..2 {
            data[team] = render(i, team)
        }
    } else {
        data[0] = h.rules.snapshot(i)
        data[1] = data[0].clone()
    }
    for p in *h.peers {
        if p.room != i + 1 {
            continue
        }
        if result.finished {
            p.player = lookup(*h.db, p.player.id)?
            p.room = 0
            receipt := friendly ? arena.END_FRIENDLY : !h.rooms[i].collections ? 0 : h.rooms[i].left[p.seat] ? arena.END_INACTIVE : arena.END_SETTLED
            if friendly {
                // Waiting guests must opt into the next game. Restore the
                // build from the actual seat, including after reconnect.
                seat := &h.rooms[i].roster.players[p.seat]
                p.member = {code: h.rooms[i].party_code, slot: p.seat, captain: h.rooms[i].captain == p.player.id}
                p.hero, p.costume, p.build, p.ranked = seat.hero, seat.skin, seat.build, false
            }
            send(*p, {kind: arena.Notice.End, slot: p.seat, profile: p.player, ack: receipt, count: grants[p.seat], data: data[p.seat % 2].clone()})
            if h.rooms[i].collections {
                report(*p, collection(*h.db, p.player.id)?)
            }
        } else if ws.buffered(*p.socket) < 8192 {
            send(*p, {kind: arena.Notice.Frame, slot: p.seat, ack: h.rooms[i].pads[p.seat].seq, seconds: result.handover[p.seat], data: data[p.seat % 2].clone()})
        }
    }
    if result.finished {
        if friendly {
            code := h.rooms[i].party_code
            publish_party(*h, code, -1)
        }
        h.rooms[i] = {}
    }
    return ok
}

pub fun serve(args: &list[string], rules: Rules) -> void or string {
    if serverops.command(args, rules.name, extra: "  [адрес:порт] [путь к базе]", events: "Сообщений", active: "Подключений")? {
        return ok
    }
    address := args.len > 1 ? args[1].clone() : "127.0.0.1:{rules.port}"
    path := args.len > 2 ? args[2].clone() : "{rules.name}.kdb"
    db := database(&path)?
    server := ws.listen(&address, message_limit: 16384, queued_limit: 65536, timeout: 6)?
    monitor := serverops.start(rules.name)
    defer serverops.stop(*monitor)
    fmt.println("{rules.name} • {address} • {arena.HZ} Hz")
    h := Host{db: db, rules: rules}
    previous := time.now()
    carry := 0.0
    step := 1.0 / f64(arena.HZ)
    for !os.stopping() {
        messages := receive(*h, *server)?
        serverops.tick(*monitor, messages, h.peers.len)
        now := time.now()
        carry += math.min(0.2, f64(now - previous) / 1000000000.0)
        previous = now
        for carry >= step {
            carry -= step
            matchmake(*h)
            for i in 0..h.rooms.len {
                if h.rooms[i].key != "" {
                    run_room(*h, i)?
                }
            }
        }
        time.sleep(h.peers.len == 0 ? 0.012 : 0.003)
    }
    return ok
}
