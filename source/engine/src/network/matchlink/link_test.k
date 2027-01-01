package matchlink

import "arena"
import "std:binary"

@test fun rejection_survives_disconnect_but_clears_on_account_or_change() {
    l := empty()
    l.ready, l.connected, l.queued = true, true, true
    denied := arena.Event{kind: arena.Notice.Denied, ack: arena.VERSION_DENIED, data: "version"}
    assert(consume(*l, *denied))
    assert(l.incompatible && !l.connected && !l.queued)
    reconnect(*l)
    assert(l.incompatible && l.problem != "")
    account := arena.Event{kind: arena.Notice.Account, profile: {id: 11}}
    assert(consume(*l, *account))
    assert(l.connected && !l.incompatible && l.problem == "")
    legacy := arena.Event{kind: arena.Notice.Denied, data: "Несовместимая версия игры"}
    assert(consume(*l, *legacy) && l.incompatible)
    assert(change_server(*l, "ws://127.0.0.1:7212/"))
    assert(!l.incompatible && l.problem == "" && !l.connected)
}

@test fun a_shop_error_must_not_disconnect_a_player() {
    l := empty()
    l.connected, l.purchasing = true, true
    e := arena.Event{kind: arena.Notice.Denied, data: "Нет осколков"}
    assert(consume(*l, *e))
    assert(l.connected && !l.purchasing && !l.incompatible && l.problem == e.data)
    assert(!arena.incompatible({kind: arena.Notice.Frame, ack: arena.VERSION_DENIED}))
}

@test fun an_account_and_a_resumed_seat_can_arrive_in_different_polls() {
    l := empty()
    l.game = 2
    l.seq, l.ack = 80, 72
    l.pending = {seq: 80, edge: 4, held: 1}
    login := arena.Event{kind: arena.Notice.Account, profile: {id: 72, rating: 1720}, ack: arena.RESUMING}
    assert(consume(*l, *login))
    assert(!l.connected && !l.playing && l.profile.id == 72)
    roster := arena.training(0, 2, 0)
    roster.players[0].id = 0
    roster.players[4].id = 72
    begin := arena.Event{kind: arena.Notice.Begin, slot: 4, data: binary.encode_compact(roster), count: 1}
    assert(consume(*l, *begin))
    assert(l.connected && l.playing && l.slot == 4)
    assert(l.seq == 0 && l.ack == 0 && l.pending == arena.Pad{})
    ending := arena.Event{kind: arena.Notice.End, slot: 4, profile: {id: 72, rating: 1737}}
    assert(consume(*l, *ending))
    assert(l.starting_rating == 1720 && l.profile.rating - l.starting_rating == 17)
}

@test fun optional_app_data_never_overwrites_settings_or_credentials() {
    l := empty()
    l.settings, l.key = "controls", "user"
    assert(!save_app_data(*l, "extra"))
    l.ready = true
    assert(!save_app_data(*l, "extra") && app_data(&l) == "")
    l.saved = true
    data: string
    for _ in 0..2049 {
        data.push(0)
    }
    assert(!save_app_data(*l, &data))
    assert(!l.pending_flush && l.saved && l.key == "user" && l.settings == "controls")
}

@test fun private_lobby_rejects_stale_wrong_seat_and_invalid_member_snapshots() {
    l := empty()
    l.profile.id = 35
    l.parties, l.party_wait = true, true
    p := arena.Party{code: 123459, revision: 142, leader: 4, ready: 16}
    p.players[4] = {hero: 1, id: 35}
    e := arena.Event{kind: arena.Notice.Party, slot: 4, data: binary.encode_compact(p)}
    assert(consume(*l, *e) && l.party == p && l.party_wait)
    e.ack = 1
    e.slot = 3
    assert(!consume(*l, *e) && l.party_wait)
    e.slot = 4
    assert(consume(*l, *e) && !l.party_wait)
    p.players[0] = {id: 108, hero: 4}
    e.data = binary.encode_compact(p)
    assert(!consume(*l, *e) && l.party.players[0].id == 0)
    p.players[0] = {id: 108, hero: 2}
    e.data = binary.encode_compact(p)
    l.party_leaving = true
    assert(!consume(*l, *e))
    e = {kind: arena.Notice.Lobby}
    assert(consume(*l, *e) && !l.party_leaving && l.party.code == 0)
}
