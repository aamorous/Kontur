package matchlink

import "arena"
import "std:binary"

pub fun party_order(l: *Link, order: arena.Order, hero: int = 0, code: int = 0) -> bool {
    if !l.connected || !l.parties || l.party_wait || l.party_leaving || l.playing || l.queued || l.purchasing {
        return false
    }
    create := order.kind == arena.PartyAction.Create
    join_room := order.kind == arena.PartyAction.Join
    if (create || join_room) != (l.party.code == 0) {
        return false
    }
    if join_room && !arena.party_code(order.code) {
        return false
    }
    if !join_room {
        order.code = l.party.code
    }
    l.party_wait = send(*l, {action: arena.Action.Party, hero: hero, build: code, revision: l.party.revision, data: binary.encode_compact(order)})
    return l.party_wait
}

fun consume_party(l: *Link, e: &arena.Event) -> bool {
    if !l.parties || l.party_leaving || l.playing || l.queued || e.slot < 0 || e.slot >= arena.SEATS {
        return false
    }
    board: arena.Party
    switch binary.decode_compact(e.data, *board, max_alloc: 1024) {
    case ok:
    case fail:
        return false
    }
    if !arena.valid_party(board) || board.players[e.slot].id != l.profile.id {
        return false
    }
    if accepts := l.accepts {
        for m in &board.players {
            if m.id != 0 && !accepts(m.build) {
                return false
            }
        }
    }
    l.party = board
    if e.ack == 1 {
        l.party_wait = false
    }
    l.problem = ""
    return true
}
