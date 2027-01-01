package arena

@test fun party_board_has_a_captain_unique_slots_and_only_real_ready_players() {
    p := Party{code: 413723, revision: 6, leader: 2, ready: 4}
    p.players[2] = {id: 8, hero: 1, skin: 2}
    p.players[3] = {id: 24, hero: 2, skin: 1}
    assert(valid_party(p) && members(p) == 2 && waiting(p) == 1)
    assert(party_seat(p, 24) == 3 && party_seat(p, 0) == -1)
    p.ready |= 8
    assert(valid_party(p) && waiting(p) == 0)
    p.players[0].id = 8
    assert(!valid_party(p))
    p.players[0] = {}
    p.ready |= 1
    assert(!valid_party(p))
    p.ready = 8
    assert(!valid_party(p))
    assert(!party_code(99999) && party_code(100000) && party_code(999999) && !party_code(1000000))
}
