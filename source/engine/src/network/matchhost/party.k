// Waiting rooms live on authenticated peers. Never keep a socket index
// across scheduler turns: swap_remove can change every index on a drop.
package matchhost

import "arena"
import "std:binary"
import "std:crypto"

struct Membership {
    code, slot, revision: int
    captain, ready: bool
}

fun party_snapshot(peers: &list[Peer], code: int) -> arena.Party {
    board := arena.Party{code: code, leader: -1}
    for p in &peers {
        if p.member.code != code || code == 0 {
            continue
        }
        i := p.member.slot
        board.players[i] = {id: p.player.id, hero: p.hero, skin: p.costume, build: p.build}
        board.revision = p.member.revision
        if p.member.captain {
            board.leader = i
        }
        if p.member.ready || p.member.captain {
            board.ready |= 1 << i
        }
    }
    return board
}

// If the original leader left or disconnected, the first occupied seat
// inherits the start button. Guests are never left in an ownerless room.
fun refresh_party(peers: *list[Peer], code, revision: int) -> arena.Party {
    leader, first := -1, arena.SEATS
    for p in &peers {
        if p.member.code == code {
            if p.member.captain {
                leader = p.member.slot
            }
            if p.member.slot < first {
                first = p.member.slot
            }
        }
    }
    if leader < 0 {
        leader = first
    }
    for p in *peers {
        if p.member.code == code {
            p.member.captain = p.member.slot == leader
            p.member.revision = revision
        }
    }
    return party_snapshot(peers, code)
}

fun publish_party(h: *Host, code, sender: int) {
    if code == 0 {
        return
    }
    h.party_revision = h.party_revision % 2000000000 + 1
    board := refresh_party(*h.peers, code, h.party_revision)
    if board.leader < 0 {
        return
    }
    data := binary.encode_compact(board)
    for i, p in *h.peers {
        if p.member.code == code {
            send(*p, {kind: arena.Notice.Party, slot: p.member.slot, ack: sender == i ? 1 : 0, data: data.clone()})
        }
    }
}

fun exit_party(h: *Host, index: int) {
    code := h.peers[index].member.code
    if code != 0 {
        h.peers[index].member = {}
        publish_party(*h, code, -1)
    }
}

fun code_in_use(h: &Host, code: int) -> bool {
    for p in &h.peers {
        if p.member.code == code {
            return true
        }
    }
    for r in &h.rooms {
        if r.party_code == code {
            return true
        }
    }
    return false
}

fun create_code(h: &Host) -> int {
    for _ in 0..32 {
        bytes := crypto.random(3)
        n := int(bytes[0]) | (int(bytes[1]) << 8) | (int(bytes[2]) << 16)
        if n >= 16200000 {
            continue
        }
        code := 100000 + n % 900000
        if !code_in_use(h, code) {
            return code
        }
    }
    return 0
}

// Start friends on the captain's side until it is full. They may freely
// move to any unoccupied slot, including the other side, before Ready.
fun first_free(board: &arena.Party) -> int {
    for side in 0..2 {
        for row in 0..3 {
            i := 2 * row + (board.leader + side) % 2
            if board.players[i].id == 0 {
                return i
            }
        }
    }
    return -1
}

fun start_party(h: *Host, index, revision: int) {
    member := h.peers[index].member
    if !member.captain {
        deny(*h.peers[index], "Начать матч может только ведущий")
        return
    }
    board := party_snapshot(h.peers, member.code)
    if revision != board.revision || !arena.valid_party(board) {
        deny(*h.peers[index], "Состав изменился. Проверьте команды")
        return
    }
    if arena.waiting(board) != 0 {
        deny(*h.peers[index], "Дождитесь готовности друзей")
        return
    }
    room := -1
    for i, r in &h.rooms {
        if r.key == "" {
            room = i
            break
        }
    }
    if room < 0 {
        deny(*h.peers[index], "Все арены заняты. Попробуйте позже")
        return
    }
    group, order: int[6]
    count := 0
    for i, p in &h.peers {
        if p.member.code == member.code {
            group [count], order[count] = i, p.member.slot
            count += 1
        }
    }
    next := count
    for i, p in &board.players {
        if p.id == 0 {
            order[next] = i
            next += 1
        }
    }
    captain := h.peers[index].player.id
    seat_players(*h, room, group, count, order, member.code, captain)
}

fun party_request(h: *Host, index: int, req: &arena.Request) -> void or string {
    h.peers[index].party_requests += 1
    if !h.rules.parties || h.peers[index].room != 0 || h.peers[index].queued != 0 || req.ranked {
        deny(*h.peers[index], "Комната сейчас недоступна")
        return ok
    }
    if h.peers[index].party_requests > 8 {
        deny(*h.peers[index], "Подождите секунду")
        return ok
    }
    order: arena.Order
    switch binary.decode_compact(req.data, *order, max_alloc: 64) {
    case ok:
    case fail:
        deny(*h.peers[index], "Неверная команда комнаты")
        return ok
    }
    current := h.peers[index].member
    entering := order.kind == arena.PartyAction.Create || order.kind == arena.PartyAction.Join
    if entering != (current.code == 0) || !entering && order.code != current.code {
        deny(*h.peers[index], "Комната изменилась")
        return ok
    }
    code, slot := current.code, current.slot
    if entering {
        if order.kind == arena.PartyAction.Create {
            code = create_code(h)
            if code == 0 {
                deny(*h.peers[index], "Не удалось создать комнату")
                return ok
            }
        } else {
            code = order.code
            if !arena.party_code(code) {
                deny(*h.peers[index], "Введите шесть цифр")
                return ok
            }
            board := party_snapshot(h.peers, code)
            if board.leader < 0 {
                deny(*h.peers[index], "Комната не найдена или матч уже идёт")
                return ok
            }
            slot = first_free(board)
            if slot < 0 {
                deny(*h.peers[index], "Комната заполнена")
                return ok
            }
        }
    }
    switch order.kind {
    case Create, Join, Hero:
        if req.hero < 0 || req.hero >= 3 {
            deny(*h.peers[index], "Выберите класс")
            return ok
        }
        if accepts := h.rules.validate_build {
            if !accepts(req.build) {
                deny(*h.peers[index], "Проверьте снаряжение")
                return ok
            }
        }
        skin := h.peers[index].player.skin
        if h.rules.collections {
            c := collection(*h.db, h.peers[index].player.id)?
            skin = arena.costume(c, req.hero)
        }
        h.peers[index].hero, h.peers[index].costume, h.peers[index].build = req.hero, skin, req.build
        h.peers[index].map_id, h.peers[index].ranked = 0, false
        h.peers[index].member = {code: code, slot: slot, captain: current.captain || order.kind == arena.PartyAction.Create}
    case Seat:
        board := party_snapshot(h.peers, code)
        if order.seat < 0 || order.seat >= arena.SEATS || board.players[order.seat].id != 0 {
            deny(*h.peers[index], "Место уже занято")
            return ok
        }
        h.peers[index].member.slot, h.peers[index].member.ready = order.seat, false
    case Ready:
        h.peers[index].member.ready = order.ready
    case Start:
        start_party(*h, index, req.revision)
        return ok
    default:
        deny(*h.peers[index], "Неверная команда комнаты")
        return ok
    }
    publish_party(*h, code, index)
    return ok
}
