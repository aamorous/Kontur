// Poll from the render thread. Persist tokens per endpoint, so changing
// servers never discloses a previous server's bearer credential.
package matchlink

import "arena"
import "engine:internal/platform"
import "storage"
import "std:ws"
import "std:math"
import "std:crypto"
import "std:build"
import "std:binary"
import "std:strings"
import "std:time"

pub struct Link {
    pub endpoint, problem: string
    pub profile: arena.Profile
    pub starting_rating: int
    pub party: arena.Party
    pub parties, party_wait, friendly: bool
    party_leaving: bool
    pub roster: arena.Roster
    pub collection: arena.Collection
    pub got_collection, purchasing: bool
    pub accepts: (fun(int) -> bool)?
    pub leaders: arena.Leaders
    pub ready, connected, queued, playing, ranked, saved, incompatible: bool
    pub slot, count, countdown, ping, ack, seq: int
    pub settings: string
    pub game, revision: int
    store: storage.Store
    socket: ws.Socket
    key: string
    retry, sent_ping, last_packet, last_send: i64
    hello, tried, pending_flush, endpoint_override: bool
    pending: arena.Pad
    ping_id: int
}

pub fun empty() -> Link = {socket: ws.empty_socket(), store: storage.empty_store()}

pub fun url(origin, path: &string) -> string {
    if strings.starts(origin, "https://") || strings.starts(origin, "http://") {
        return "ws{origin[4..]}{path}"
    }
    return ""
}

pub fun open(name: &string, game, port: int, args: &list[string]) -> Link {
    l := empty()
    l.game = game
    l.profile.rating = 1000
    when build.os == "web" {
        l.endpoint = url(platform.page_origin(), "/{name}/match")
    } else {
        l.endpoint = "ws://127.0.0.1:{port}/"
        for i in 1..args.len {
            if strings.starts(args[i], "server=") {
                l.endpoint = args[i][7..].clone()
                l.endpoint_override = true
            }
        }
    }
    switch s in storage.open(name, max_bytes: 2048, budget_bytes: 65536, entries: 32) {
    case ok:
        l.store = s
        l.saved = true
    case fail:
        l.problem = "Локальное хранилище недоступно"
    }
    return l
}

fun read(l: &Link, name: &string) -> string {
    if !l.saved {
        return ""
    }
    value := storage.read(l.store, name) or none
    return value or ""
}

fun write(l: *Link, name, value: &string) {
    if l.saved {
        switch storage.write(*l.store, name, value) {
        case ok:
            l.pending_flush = true
        case fail:
            l.saved = false
            l.problem = "Профиль не сохранён"
        }
    }
}

pub fun save(l: *Link, settings: &string) {
    l.settings = settings.clone()
    write(*l, "settings", settings)
}

// Independent, bounded slots keep saved builds, touch layouts and shared
// settings separate. Callers cannot select credential keys.
pub enum DataSlot {
    Application
    Controls
}

pub fun app_data(l: &Link, slot: DataSlot = DataSlot.Application) -> string {
    return l.ready ? read(l, slot == DataSlot.Controls ? "controls" : "application") : ""
}

pub fun save_app_data(l: *Link, bytes: &string, slot: DataSlot = DataSlot.Application) -> bool {
    if !l.ready || !l.saved || bytes.len > 2048 {
        return false
    }
    write(*l, slot == DataSlot.Controls ? "controls" : "application", bytes)
    return l.saved
}

fun key(l: &Link) -> string = "session-{crypto.hex(crypto.sha256(l.endpoint))}"

fun reconnect(l: *Link) {
    ws.close(*l.socket)
    l.socket = ws.empty_socket()
    l.hello, l.connected, l.tried, l.queued, l.playing = false, false, false, false, false
    l.got_collection, l.purchasing = false, false
    l.parties, l.party_wait, l.party_leaving, l.friendly = false, false, false, false
    l.party = {}
    l.retry, l.sent_ping, l.last_send = 0, 0, 0
    l.seq, l.ack, l.ping, l.pending = 0, 0, 0, {}
}

pub fun change_server(l: *Link, address: &string) -> bool {
    if l.playing || l.queued || address.len < 6 || address.len > 256 || (!strings.starts(address, "ws://") && !strings.starts(address, "wss://")) {
        return false
    }
    for byte in &address {
        if byte <= 32 || byte > 126 || byte == '@' || byte == '#' || byte == '\\' {
            return false
        }
    }
    reconnect(*l)
    l.endpoint = address.clone()
    l.key = read(l, key(l))
    write(*l, "endpoint", address)
    l.profile = {rating: 1000}
    l.leaders = {}
    l.collection = {}
    l.incompatible = false
    l.problem = ""
    return true
}

fun send(l: *Link, req: arena.Request) -> bool {
    req.game, req.version = l.game, arena.protocol(l.revision)
    return ws.send_binary(*l.socket, binary.encode_compact(req))
}

pub fun join(l: *Link, map_id: int, hero: int, ranked: bool, code: int = 0) -> bool {
    if !l.connected || l.playing || l.queued || l.purchasing || l.party.code != 0 || l.party_wait {
        return false
    }
    if !send(*l, {action: arena.Action.Join, map_id: map_id, hero: hero, ranked: ranked, build: code}) {
        return false
    }
    l.queued, l.ranked = true, ranked
    l.count, l.countdown = 1, arena.QUICK_WAIT
    l.problem = ""
    return true
}

pub fun chat(l: *Link, msg: &arena.Signal) -> bool {
    return l.connected && l.playing && arena.valid_signal(msg) && send(*l, {action: arena.Action.Chat, data: binary.encode_compact(msg)})
}

pub fun purchase(l: *Link, action: arena.Action, hero, skin: int) -> bool {
    if !l.connected || !l.got_collection || l.playing || l.queued || l.purchasing || (action != arena.Action.Chest && action != arena.Action.Acquire && action != arena.Action.Wear) {
        return false
    }
    l.purchasing = send(*l, {action: action, hero: hero, skin: skin, revision: l.collection.revision})
    return l.purchasing
}

pub fun leave(l: *Link) {
    if l.connected && (l.playing || l.queued || l.party_wait || l.friendly || l.party.code != 0) {
        l.party_leaving = l.parties
        _ = send(*l, {action: arena.Action.Leave})
    }
    l.party, l.party_wait, l.friendly = {}, false, false
    l.queued, l.playing = false, false
}

pub fun equip(l: *Link, skin: int) -> bool {
    if !arena.unlocked(skin, l.profile) || l.playing || l.queued {
        return false
    }
    if l.connected {
        return send(*l, {action: arena.Action.Equip, skin: skin})
    }
    l.profile.skin = skin
    return true
}

pub fun board(l: *Link) {
    if l.connected {
        _ = send(*l, {action: arena.Action.Board})
    }
}

pub fun control(l: *Link, pad: arena.Pad, directed_edges: int = 0) {
    if !l.playing || !l.connected {
        return
    }
    l.pending = arena.merge_pad(l.pending, pad, directed_edges)
    if (l.last_send > 0 && time.since(l.last_send) < 0.030 && l.pending.edge == 0) || ws.buffered(*l.socket) > 2048 {
        return
    }
    pad = l.pending
    pad.seq = l.seq + 1
    if send(*l, {action: arena.Action.Control, pad: pad}) {
        l.last_send = time.now()
        l.seq, l.pending = pad.seq, {}
    }
}

fun valid_profile(p: &arena.Profile) -> bool {
    return p.id > 0 && p.skin >= 0 && p.skin < 6 && p.rating >= 0 && p.rating <= 10000000 && p.played >= 0 && p.wins >= 0 && p.wins <= p.played && p.deaths >= 0 && p.kills >= 0
}

fun consume(l: *Link, e: *arena.Event) -> bool {
    if (e.kind == arena.Notice.Account || e.kind == arena.Notice.End) && !valid_profile(e.profile) {
        return false
    }
    switch e.kind {
    case Account:
        l.profile = e.profile
        l.parties = e.count == arena.PARTY_SUPPORT
        // The lobby may act on a fresh account immediately. During
        // reconnect keep the game suspended until Begin supplies the
        // seat and resets the per-connection input sequence.
        l.connected, l.incompatible = e.ack != arena.RESUMING, false
        l.problem = ""
        if e.data != "" {
            l.key = e.data.clone()
            write(*l, key(l), e.data)
        }
    case Expired:
        l.key = ""
        _ = send(*l, {action: arena.Action.Login})
    case Begin:
        if e.slot < 0 || e.slot >= arena.SEATS {
            return false
        }
        roster: arena.Roster
        switch binary.decode_compact(e.data, *roster, max_alloc: 16384) {
        case ok:
            if roster.map_id < 0 || roster.map_id >= (l.game == 1 ? 2 : 1) || e.count < 0 || e.count > arena.SEATS || roster.players[e.slot].id != l.profile.id {
                return false
            }
            for seat in &roster.players {
                if seat.hero < 0 || seat.hero >= 3 || seat.skin < 0 || seat.skin >= (l.game == 2 ? 3 : 6) || seat.id < 0 {
                    return false
                }
                if accepts := l.accepts {
                    if !accepts(seat.build) {
                        return false
                    }
                }
            }
            // Also valid when a fresh process resumes an existing match.
            // End can arrive in this same poll and replace l.profile.
            l.party, l.party_wait = {}, false
            l.friendly = l.parties && e.seconds == arena.FRIENDLY_MATCH && !e.ranked
            l.starting_rating = l.profile.rating
            l.connected = true
            l.roster = roster
            l.slot, l.playing, l.queued, l.count, l.ranked = e.slot, true, false, e.count, e.ranked
            l.seq, l.pending, l.ack = 0, {}, 0
        case fail:
            return false
        }
    case Frame:
        l.ack = e.ack
    case End:
        l.profile = e.profile
        l.playing, l.queued = false, false
    case Queued:
        l.count, l.countdown = e.count, e.seconds
    case Party:
        return consume_party(*l, e)
    case Lobby:
        l.party, l.party_wait, l.friendly, l.party_leaving = {}, false, false, false
        l.playing, l.queued = false, false
    case Board:
        board: arena.Leaders
        switch binary.decode_compact(e.data, *board, max_alloc: 16384) {
        case ok:
            if board.rows.len > 8 {
                return false
            }
            for row in &board.rows {
                if !valid_profile(row) {
                    return false
                }
            }
            l.leaders = board
        case fail:
            return false
        }
    case Pong:
        if e.ack == l.ping_id {
            l.ping = math.min(9999, int(time.since(l.sent_ping) * 1000))
        }
    case Chat:
        if !l.playing || e.slot < 0 || e.slot >= arena.SEATS || e.slot % 2 != l.slot % 2 {
            return false
        }
        msg: arena.Signal
        switch binary.decode_compact(e.data, *msg, max_alloc: 512) {
        case ok:
            return arena.valid_signal(&msg)
        case fail:
            return false
        }
    case Collection:
        c: arena.Collection
        switch binary.decode_compact(e.data, *c, max_alloc: 256) {
        case ok:
            if !arena.valid_collection(c) || e.count < 0 || e.count > arena.STYLES || (e.count > 0 && (c.owned & (1 << (e.count - 1))) == 0) {
                return false
            }
            l.collection, l.got_collection, l.purchasing = c, true, false
        case fail:
            return false
        }
    case Denied:
        l.party_wait = false
        l.purchasing = false
        if arena.incompatible(e) {
            l.incompatible = true
            l.connected, l.playing = false, false
            l.problem = "Версии игры и сервера различаются. Обновите игру или смените сервер."
        } else {
            l.problem = e.data.clone()
        }
        l.queued = false
    }
    return true
}

pub fun poll(l: *Link) -> list[arena.Event] {
    out: list[arena.Event]
    if !l.ready {
        if l.saved {
            switch state in storage.ready(l.store) {
            case ok:
                if !state {
                    return out
                }
            case fail:
                l.saved = false
            }
        }
        l.ready = true
        l.settings = read(l, "settings")
        when build.os != "web" {
            // Native settings persist on desktops too. The explicit
            // server= argument always has priority, including server=.
            if !l.endpoint_override {
                endpoint := read(l, "endpoint")
                if endpoint != "" {
                    l.endpoint = endpoint
                }
            }
        }
        l.key = read(l, key(l))
    }
    if l.pending_flush {
        switch done in storage.flush(l.store) {
        case ok:
            l.pending_flush = !done
        case fail:
            l.saved, l.pending_flush = false, false
            l.problem = "Профиль не сохранён"
        }
    }
    if l.endpoint == "" {
        return out
    }
    if !l.tried && (l.retry == 0 || time.since(l.retry) > 4) {
        l.socket = ws.connect(l.endpoint, message_limit: 16384, queued_limit: 262144, timeout: 5)
        l.tried = true
        l.last_packet = time.now()
    }
    if !l.tried {
        return out
    }
    status := ws.state(*l.socket)
    // A denial or the final score and a close frame can arrive in the
    // same poll. Drain notices before disposing of the socket.
    for m in &ws.receive(*l.socket) {
        if !m.binary {
            continue
        }
        e: arena.Event
        switch binary.decode_compact(m.text, *e, max_alloc: 32768) {
        case ok:
            l.last_packet = time.now()
            if consume(*l, *e) && (e.kind == arena.Notice.Begin || e.kind == arena.Notice.Frame || e.kind == arena.Notice.End || e.kind == arena.Notice.Chat || e.kind == arena.Notice.Party || e.kind == arena.Notice.Collection || e.kind == arena.Notice.Denied) {
                out.push(e)
            }
        case fail:
            l.problem = "Не удалось прочитать ответ сервера"
        }
    }
    if status == ws.State.Closed || status == ws.State.Failed || time.since(l.last_packet) > 10 {
        reconnect(*l)
        l.retry = time.now()
        if !l.incompatible {
            l.problem = "Нет связи с сервером"
        }
        return out
    }
    if status != ws.State.Open {
        return out
    }
    if !l.hello {
        l.hello = send(*l, {action: arena.Action.Login, token: l.key.clone()})
    }
    if l.connected && (l.sent_ping == 0 || time.since(l.sent_ping) > 2) {
        l.sent_ping = time.now()
        l.ping_id += 1
        _ = send(*l, {action: arena.Action.Ping, pad: {seq: l.ping_id}})
    }
    return out
}

pub fun close(l: *Link) {
    ws.close(*l.socket)
    storage.close(*l.store)
}
