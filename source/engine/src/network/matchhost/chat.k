package matchhost

import "arena"
import "std:time"
import "std:binary"

// No client-supplied sender or channel. Only seats in this match with
// the same team parity receive the event, including the sender.
fun chat(h: *Host, index: int, data: &string) {
    room, seat := h.peers[index].room, h.peers[index].seat
    if room == 0 || data.len > 240 {
        return
    }
    last := h.rooms[room - 1].last_chat[seat]
    if last != 0 && time.since(last) < 0.75 {
        return
    }
    msg: arena.Signal
    switch binary.decode_compact(data, *msg, max_alloc: 512) {
    case ok:
        if !arena.valid_signal(&msg) {
            return
        }
    case fail:
        return
    }
    h.rooms[room - 1].last_chat[seat] = time.now()
    event := arena.Event{kind: arena.Notice.Chat, slot: seat, data: binary.encode_compact(msg)}
    for p in *h.peers {
        if p.room == room && !p.drop && p.seat % 2 == seat % 2 {
            send(*p, &event)
        }
    }
}
