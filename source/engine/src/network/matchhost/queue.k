package matchhost

import "arena"
import "std:crypto"
import "std:time"
import "std:math"

fun eligible(first, other: &Peer) -> bool {
    if other.queued == 0 || first.ranked != other.ranked || first.map_id != other.map_id {
        return false
    }
    if !first.ranked {
        return true
    }
    // Expand the search as the older player waits.
    delay := time.since(math.min(first.queued, other.queued))
    return math.abs(first.player.rating - other.player.rating) <= 120 + int(delay / 5) * 60
}

// Enumerate the at most ten distinct team splits. Keep the human count
// within one per side, price duplicate classes against the rating gap and
// let bots fill the missing roles. No forced restrictions on player picks.
fun draft(heroes, ratings: int[6], size: int) -> int[6] {
    best := 1000000000
    seats: int[6]
    for mask in 0..(1 << size) {
        if (mask & 1) != 0 {
            continue
        }
        n: int[2]
        used: int[2]
        penalty, gap := 0, 0
        candidate: int[6]
        for i in 0..size {
            team := (mask >> i) & 1
            role := 1 << heroes[i]
            if (used[team] & role) != 0 {
                penalty += 96
            }
            used[team] |= role
            candidate[i] = n[team] * 2 + team
            n[team] += 1
            gap += (ratings[i] - 1000) * (team == 0 ? 1 : -1)
        }
        if math.abs(n[0] - n[1]) > 1 {
            continue
        }
        value := penalty + math.abs(gap)
        if value >= best {
            continue
        }
        best = value
        for i in size..arena.SEATS {
            team := n[0] > n[1] ? 1 : 0
            candidate[i] = n[team] * 2 + team
            n[team] += 1
        }
        seats = candidate
    }
    return seats
}

fun assign(h: *Host, room: int, group: int[6], size: int) {
    // Seed teams in a snake draft, so adjacent ratings are opponents.
    order: int[6] = {0, 1, 3, 2, 4, 5}
    for i in 1..size {
        j := i
        for j > 0 && h.peers[group [j]].player.rating > h.peers[group [j - 1]].player.rating {
            group [j], group [j - 1] = group [j - 1], group [j]
            j -= 1
        }
    }
    if h.rules.collections {
        heroes, ratings: int[6]
        for i in 0..size {
            p := &h.peers[group [i]]
            heroes[i], ratings[i] = p.hero, p.player.rating
        }
        order = draft(heroes, ratings, size)
        if h.peers[group [0]].ranked && int(crypto.random(1)[0]) % 2 == 1 {
            for seat in *order {
                seat ^= 1
            }
        }
    }
    seat_players(*h, room, group, size, order, 0, 0)
}

// A private match uses the same spawn, role fill, connection handling and
// server-authoritative simulation. Only its seating order is different.
fun seat_players(h: *Host, room: int, group: int[6], size: int, order: int[6], code, captain: int) {
    r := Room{party_code: code, captain: captain, collections: h.rules.collections, key: crypto.hex(crypto.random(12)), roster: {map_id: h.peers[group [0]].map_id, ranked: code == 0 && h.peers[group [0]].ranked}}
    used: int[2]
    for i in 0..size {
        p := &h.peers[group [i]]
        seat := order[i]
        r.roster.players[seat] = {id: p.player.id, hero: p.hero, skin: r.collections ? p.costume : p.player.skin, build: p.build}
        r.ratings[seat] = p.player.rating
        used[seat % 2] |= 1 << p.hero
    }
    for i in size..6 {
        seat := order[i]
        hero := 0
        for hero < 2 && (used[seat % 2] & (1 << hero)) != 0 {
            hero += 1
        }
        r.roster.players[seat] = {hero: hero, skin: i % 3}
        used[seat % 2] |= 1 << hero
    }
    h.rooms[room] = r
    h.rules.start(room, h.rooms[room].roster)
    for i in 0..size {
        h.peers[group [i]].member = {}
        attach(*h.peers[group [i]], *h.rooms, room, order[i])
    }
}

fun matchmake(h: *Host) {
    now := time.now()
    for i in 0..h.peers.len {
        if h.peers[i].queued == 0 {
            continue
        }
        group: int[6]
        size := 1
        group [0] = i
        oldest := h.peers[i].queued
        for j in 0..h.peers.len {
            if j != i && eligible(h.peers[i], h.peers[j]) {
                oldest = math.min(oldest, h.peers[j].queued)
                group [size] = j
                size += 1
                if size == 6 {
                    break
                }
            }
        }
        remaining := math.max(0, arena.QUICK_WAIT - int(time.since(oldest)))
        if size == 6 || (!h.peers[i].ranked && remaining == 0) {
            for k in 0..h.rooms.len {
                if h.rooms[k].key == "" {
                    assign(*h, k, group, size)
                    break
                }
            }
        }
        if h.peers[i].queued > 0 && (h.peers[i].reported == 0 || time.since(h.peers[i].reported) >= 0.5) {
            h.peers[i].reported = now
            send(*h.peers[i], {kind: arena.Notice.Queued, count: size, seconds: remaining})
        }
    }
}
