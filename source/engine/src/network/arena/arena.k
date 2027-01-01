// Shared six-seat team protocol. Even seats play blue, odd seats play red.
// Payloads contain scalar fields so native and WASM use the same wire layout.
package arena

import "std:math"

pub const VERSION = 2
pub const SEATS = 6
pub const ROOMS = 24
pub const HZ = 30
pub const DT: f32 = 1.0 / 30.0
pub const QUICK_WAIT = 5

// Each game owns its snapshots and loadout encoding. Reject mismatches
// before login without changing the wire version of other games.
pub fun protocol(revision: int) -> int = VERSION | (revision << 8)

pub enum Action {
    Login
    Join
    Cancel
    Control
    Equip
    Leave
    Ping
    Board
    Chat
    Chest
    Acquire
    Wear
    Party
}

pub enum Notice {
    Account
    Queued
    Begin
    Frame
    End
    Lobby
    Pong
    Board
    Denied
    Expired
    Chat
    Collection
    Party
}

// Each edge is consumed by exactly one physics tick, even when the next
// packet arrives before the simulation advances. Held buttons time out.
pub struct Pad {
    pub seq: int
    pub x, y, a, b: f32
    pub held, edge: int
}

// One pad has one aim vector. The latest targeted command replaces
// both the earlier skill and its aim. Other presses accumulate until
// consumed. Motion, held buttons and sequence always come from now.
pub fun merge_pad(waiting, now: &Pad, directed: int) -> Pad {
    p := now
    if (now.edge & directed) != 0 {
        p.edge |= waiting.edge - (waiting.edge & directed)
    } else {
        p.edge |= waiting.edge
        if (waiting.edge & directed) != 0 {
            p.a, p.b = waiting.a, waiting.b
        }
    }
    // A single sample with multiple targeted buttons has no order.
    // Use the lowest bit, matching the simulation's slot priority.
    targets := p.edge & directed
    if targets != 0 {
        p.edge = (p.edge - targets) | (targets & -targets)
    }
    return p
}

pub struct Request {
    pub version, game: int
    pub action: Action
    pub token: string
    pub map_id, hero, skin: int
    pub ranked: bool
    pub pad: Pad
    pub build, revision: int
    pub data: string
}

pub struct Profile {
    pub id, rating, played, wins, kills, deaths, skin: int
}

pub struct Seat {
    pub id, hero, skin, build: int
}

pub struct Roster {
    pub map_id: int
    pub ranked: bool
    pub players: Seat[6]
}

pub struct Event {
    pub kind: Notice
    pub slot, count, seconds, ack: int
    pub ranked: bool
    pub profile: Profile
    pub data: string
}

// Only Denied uses this reason code. Keep the original wire shape
// and recognise the message from hosts predating the numeric reason.
pub const VERSION_DENIED = 1
// Account may precede Begin by one or more transport polls. The account
// ack carries no input sequence; this value reserves it for that handoff.
pub const RESUMING = 2
pub const RESERVE_SECONDS = 25

pub fun incompatible(event: &Event) -> bool = event.kind == Notice.Denied && (event.ack == VERSION_DENIED || event.data == "Несовместимая версия игры")

pub struct Leaders {
    pub rows: list[Profile]
}

// Optional host-only seat supervision. Existing games leave these at zero.
// Frame.seconds belongs to the recipient. A positive value is the time
// left to act, AUTOPILOT means their seat is currently AI controlled.
// End.ack identifies a receipt and End.count contains the actual grant.
pub const AUTOPILOT = -1
pub const END_SETTLED = 1
pub const END_INACTIVE = 2

pub struct Result {
    pub handover: int[6]
    pub inactive: int
    pub finished: bool
    pub winner: int
    pub kills, deaths: int[6]
}

pub fun unlocked(skin: int, p: &Profile) -> bool {
    return skin >= 0 && (skin < 3 || (skin == 3 && p.played >= 1) || (skin == 4 && p.wins >= 1) || (skin == 5 && p.wins >= 3))
}

pub fun valid(p: &Pad) -> bool {
    return p.seq > 0 && p.seq <= 2000000000 && p.held >= 0 && p.held < 65536 && p.edge >= 0 && p.edge < 65536 &&
    math.abs(p.x) <= 1.001 && math.abs(p.y) <= 1.001 && math.abs(p.a) <= 360.01 && math.abs(p.b) <= 90.01
}

pub fun training(map_id, hero, skin: int) -> Roster {
    r := Roster{map_id: map_id}
    for i in 0..6 {
        r.players[i] = {hero: (i / 2 + hero) % 3, skin: i % 3}
    }
    r.players[0] = {id: 1, hero: hero, skin: skin}
    return r
}

pub fun players_in(r: &Roster) -> int {
    count := 0
    for p in &r.players {
        if p.id > 0 {
            count += 1
        }
    }
    return count
}
