package matchhost

import "arena"
import "std:math"
import storage "std:db"
import "std:strings"

@test fun text_is_bounded_and_sender_cannot_supply_custom_signal_payloads() {
    assert(arena.valid_signal({text: "Вместе у реки!"}))
    assert(arena.chat_text(strings.repeat("я", 64)))
    assert(!arena.chat_text(strings.repeat("я", 65)))
    assert(!arena.chat_text(strings.repeat("🍁", 41)))
    assert(!arena.chat_text("    "))
    assert(!arena.chat_text("bad\nname"))
    assert(!arena.chat_text("bad\tx"))
    assert(!arena.valid_signal({kind: 2, text: "fake"}))
    assert(!arena.valid_signal({kind: 6}))
    assert(!arena.valid_signal({kind: 3, x: 33}))
    assert(arena.valid_signal({kind: 4, x: 0, z: -10.62}))
}

@test fun collection_has_no_duplicates_and_six_distinct_costumes() {
    for i in 0..24 {
        c := arena.Collection{coins: 1000, gift: 1}
        for j in 0..6 {
            before := c
            req := arena.Request{action: arena.Action.Chest, revision: c.revision}
            item := change(*c, &req)
            assert(item > 0 && item <= 6 && c.gift == 0)
            assert(arena.valid_collection(c) && arena.remaining(c) == 5 - j)
            assert(c.coins == 1000 - 60 * j)
            who := (item - 1) / 2
            assert(arena.costume(c, who) == 1 + (item - 1) % 2)
            assert(c.owned == (before.owned | (1 << (item - 1))))
            copy := c
            assert(change(*c, &req) < 0 && copy == c)
        }
        assert(change(*c, {action: arena.Action.Chest, revision: c.revision}) < 0)
        assert(c.owned == 63 && c.coins == 700)
    }
}

@test fun purchase_requires_balance_and_ownership() {
    c := arena.Collection{coins: 120, gift: 1}
    assert(change(*c, {action: arena.Action.Wear, hero: 2, skin: 2}) < 0)
    assert(change(*c, {action: arena.Action.Acquire, hero: 2, skin: 2}) == 6)
    assert(c.coins == 0 && c.gift == 1 && arena.costume(c, 2) == 2)
    assert(change(*c, {action: arena.Action.Acquire, hero: 0, skin: 1, revision: c.revision}) < 0)
    assert(change(*c, {action: arena.Action.Chest, revision: c.revision}) > 0)
    assert(change(*c, {action: arena.Action.Chest, revision: c.revision}) < 0)
    assert(change(*c, {action: arena.Action.Wear, hero: 2, skin: 0, revision: c.revision}) == 0)
    assert(arena.costume(c, 2) == 0 && arena.owns(c, 2, 2))
}

@test fun split_roles_and_mirror_partial_rooms() {
    roles: int[6] = {0, 1, 0, 1, 2, 2}
    ratings: int[6] = {1000, 1000, 1000, 1000, 1000, 1000}
    for n in 1..7 {
        assignment := draft(roles, ratings, n)
        seats := 0
        mask, count: int[2]
        for i, k in &assignment {
            assert(k >= 0 && k < 6)
            seats |= 1 << k
            if i < n {
                count[k % 2] += 1
                mask[k % 2] |= 1 << roles[i]
            }
        }
        assert(seats == 63 && math.abs(count[0] - count[1]) <= 1)
        if n == 6 {
            assert(mask[0] == 7 && mask[1] == 7)
        }
    }
    equal := draft({0, 0, 0, 0, 0, 0}, {1150, 1110, 1080, 1060, 1020, 960}, 6)
    sums: int[2]
    for i, p in &equal {
        sums[p % 2] += int[6]{1150, 1110, 1080, 1060, 1020, 960} [i]
    }
    assert(math.abs(sums[0] - sums[1]) <= 20)
}

@test fun results_rewards_and_losses_commit_once() -> void or string {
    db := database(":memory:")?
    defer {
        _ = storage.close(&db)
    }
    r := Room{key: "alpha", collections: true, online: 63}
    r.roster.ranked = true
    for i in 0..6 {
        player, token := register(*db)?
        assert(account(*db, &token)? == player)
        r.roster.players[i].id = player.id
        r.ratings[i] = player.rating
    }
    result := arena.Result{winner: 0, finished: true}
    result.kills[0], result.deaths[0] = 2, 1
    credit(*r, result)
    r.online &= ~1
    result.kills[0], result.deaths[0] = 5, 3
    credit(*r, result)
    r.online |= 1
    result.kills[0], result.deaths[0] = 6, 4
    credit(*r, result)
    r.left[4] = true
    first := r.roster.players[0].id
    missing := db.players.get(r.roster.players[5].id)?
    db.players.delete(missing.id)?
    switch finish(*db, &r, result) {
    case ok:
        assert(false)
    case fail:
    }
    assert((lookup(*db, first)?).played == 0)
    assert((collection(*db, first)?).coins == 120)
    db.players.insert(&missing)?
    awarded := finish(*db, &r, result)?
    duplicate := finish(*db, &r, result)?
    assert(awarded[0] == 45 && awarded[4] == 0 && duplicate[0] == 0)
    p := lookup(*db, first)?
    assert(p.played == 1 && p.kills == 3 && p.deaths == 2 && p.wins == 1 && p.rating == 1016)
    assert((collection(*db, first)?).coins == 165 && (collection(*db, first)?).revision == 1)
    q := lookup(*db, r.roster.players[4].id)?
    assert(q.played == 0 && q.rating == 984 && q.wins == 0)
    assert((collection(*db, q.id)?).coins == 120)
    r.key, r.roster.ranked = "beta", false
    quick := finish(*db, &r, result)?
    assert(quick[0] == 30)
    assert((collection(*db, first)?).coins == 195 && (lookup(*db, first)?).rating == 1016)
    return ok
}

@test fun reserved_seat_expires_at_login_even_before_the_next_tick() {
    rooms: Room[24]
    rooms[4].key = "ongoing"
    rooms[4].roster.players[3].id = 17
    rooms[4].disconnected[3] = 1
    end := i64(arena.RESERVE_SECONDS) * 1000000000 + 1
    room, seat := reservation(&rooms, 17, end - 1)
    assert(room == 4 && seat == 3)
    room, seat = reservation(&rooms, 17, end)
    assert(room == -1 && seat == -1)
    rooms[4].left[3] = true
    room, seat = reservation(&rooms, 17, end - 1)
    assert(room == -1 && seat == -1)
    rooms[4].roster.players[4].id = 17
    room, seat = reservation(&rooms, 17, end)
    assert(room == 4 && seat == 4)
    room, seat = reservation(&rooms, 0, end)
    assert(room == -1 && seat == -1)
}

@test fun an_online_substitute_earns_no_personal_kills_and_receipts_observe_the_cap() -> void or string {
    db := database(":memory:")?
    defer {
        _ = storage.close(&db)
    }
    player, key := register(*db)?
    assert(account(*db, &key)? == player)
    r := Room{key: "autopilot", collections: true, online: 1}
    r.roster.players[0].id = player.id
    db.collections.insert(CollectionRow{id: player.id, coins: 99999996, gift: 1})?
    frame: arena.Result
    frame.handover[0] = arena.AUTOPILOT
    frame.kills[0], frame.deaths[0] = 4, 3
    credit(*r, frame)
    frame.handover[0] = 0
    frame.kills[0], frame.deaths[0] = 6, 4
    frame.finished = true
    credit(*r, frame)
    grants := finish(*db, &r, frame)?
    assert(grants[0] == 4 && (collection(*db, player.id)?).coins == 100000000)
    current := lookup(*db, player.id)?
    assert(current.kills == 2 && current.deaths == 1)
    r.key = "capped"
    grants = finish(*db, &r, frame)?
    assert(grants[0] == 0 && (collection(*db, player.id)?).coins == 100000000)
    return ok
}

@test fun private_table_does_not_depend_on_socket_list_order() {
    h: Host
    code := 152673
    h.peers.push({player: {id: 3}, member: {code: code, slot: 3}})
    h.peers.push({player: {id: 11}, member: {code: code, slot: 5, captain: true}})
    h.peers.push({player: {id: 7}, member: {code: code, slot: 0, ready: true}})
    h.peers.push({player: {id: 13}, member: {code: 255778, slot: 0, captain: true}})
    p := refresh_party(*h.peers, code, 4)
    assert(p.leader == 5 && arena.valid_party(p) && arena.waiting(p) == 1)
    assert(first_free(p) == 1 && p.players[0].id == 7)
    _ = h.peers.swap_remove(1)
    p = refresh_party(*h.peers, code, 5)
    assert(p.leader == 0 && arena.valid_party(p) && arena.members(p) == 2)
    assert(first_free(p) == 2 && arena.party_seat(p, 13) < 0)
    assert(code_in_use(&h, code) && code_in_use(&h, 255778))
    h.rooms[2].party_code = 319583
    assert(code_in_use(&h, 319583) && !code_in_use(&h, 319584))
}
