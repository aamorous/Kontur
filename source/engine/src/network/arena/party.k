// Private staging area. Only the server chooses a code, authenticates
// the player, resolves their appearance and announces the current roster.
package arena

pub const PARTY_SUPPORT = 1
pub const FRIENDLY_MATCH = 1
pub const END_FRIENDLY = 3

pub enum PartyAction {
    Create
    Join
    Seat
    Hero
    Ready
    Start
}

pub struct Order {
    pub kind: PartyAction
    pub code, seat: int
    pub ready: bool
}

pub struct Party {
    pub code, revision, leader, ready: int
    pub players: Seat[6]
}

pub fun party_code(code: int) -> bool = code >= 100000 && code <= 999999

pub fun party_seat(p: &Party, player: int) -> int {
    for i, m in &p.players {
        if player > 0 && m.id == player {
            return i
        }
    }
    return -1
}

pub fun members(p: &Party) -> int {
    count := 0
    for m in &p.players {
        if m.id > 0 {
            count += 1
        }
    }
    return count
}

pub fun is_ready(p: &Party, seat: int) -> bool = seat >= 0 && seat < SEATS && (p.ready & (1 << seat)) != 0

pub fun waiting(p: &Party) -> int {
    count := 0
    for i, m in &p.players {
        if m.id > 0 && i != p.leader && !is_ready(p, i) {
            count += 1
        }
    }
    return count
}

pub fun valid_party(p: &Party) -> bool {
    if !party_code(p.code) || p.revision <= 0 || p.leader < 0 || p.leader >= SEATS || p.players[p.leader].id <= 0 || p.ready < 0 || p.ready >= 1 << SEATS {
        return false
    }
    for i, m in &p.players {
        if m.id == 0 {
            if is_ready(p, i) || m.hero != 0 || m.skin != 0 || m.build != 0 {
                return false
            }
        } else if m.id < 0 || m.hero < 0 || m.hero >= 3 || m.skin < 0 || m.skin > 2 || m.build < 0 || party_seat(p, m.id) != i {
            return false
        }
    }
    return is_ready(p, p.leader)
}
