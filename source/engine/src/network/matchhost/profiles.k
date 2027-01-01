package matchhost

import "arena"
import "std:crypto"
import storage "std:db"
import "std:math"
import "std:binary"
import "std:sort"
import "std:os"
import "std:strings"

struct PlayerRow {
    id: int
    secret: string
    rating, played, wins, kills, deaths, skin: int
}

struct ResultRow {
    id: int
    key: string
    player, arena, ranked, outcome, kills, deaths, delta, finished: int
}

struct CollectionRow {
    id, coins, owned, gift, revision, equipped: int
}

struct Database {
    players: storage.Table[PlayerRow]
    results: storage.Table[ResultRow]
    collections: storage.Table[CollectionRow]
}

fun database(path: &string) -> Database or string {
    if strings.ends(path, ".kdb") && !os.exists(path) && os.exists("{path[..path.len - 4]}.sqlite3") {
        return fail "Найдена база прежней версии. Перенесите данные в {path} перед запуском сервера"
    }
    db: Database
    if path == ":memory:" {
        db = storage.open(storage.Config{storage: storage.Storage.Memory})?
    }
    else {
        db = storage.open(path)?
    }
    db.players
        .unique(p -> p.secret)?
    db.players
        .index(p -> p.rating)?
    db.results
        .unique(r -> r.key)?
    return ok db
}

fun profile(p: &PlayerRow) -> arena.Profile {
    return arena.Profile{id: p.id, rating: p.rating, played: p.played, wins: p.wins, kills: p.kills, deaths: p.deaths, skin: p.skin}
}

fun lookup(db: *Database, id: int) -> arena.Profile or string = ok profile(db.players.get(id)?)

fun account(db: *Database, token: &string) -> arena.Profile or string {
    secret := crypto.hex(crypto.sha256(token))
    rows := db.players
        .where(p -> p.secret == &secret)
        .limit(1)
        .all()?
    return ok rows.len == 1 ? profile(rows[0]) : arena.Profile{}
}

struct Registration {
    token: string
    profile: arena.Profile
}

fun register(db: *Database) -> (arena.Profile, string) or string {
    out := Registration{token: crypto.hex(crypto.random(32))}
    storage
        .transaction_with(db, *out, (tx, output) -> {
            id := tx.players.count()? == 0 ? 1 : tx.players
                .max(p -> p.id)? + 1
            row := PlayerRow{id: id, secret: crypto.hex(crypto.sha256(output.token)), rating: 1000}
            tx.players.insert(&row)?
            output.profile = profile(&row)
        })?
    return ok (out.profile, out.token.take())
}

fun equip(db: *Database, p: *arena.Profile, skin: int) -> bool or string {
    if !arena.unlocked(skin, p) {
        return ok false
    }
    if skin != p.skin {
        db.players
            .update(p.id, row -> row.skin = skin)?
        p.skin = skin
    }
    return ok true
}

fun board(db: *Database) -> string or string {
    rows := db.players
        .where(p -> p.played > 0)
        .all()?
    sort
        .by(*rows, (a, b) -> a.rating != b.rating ? a.rating > b.rating : a.wins != b.wins ? a.wins > b.wins : a.id < b.id)
    leaders: arena.Leaders
    for i in 0..math.min(8, rows.len) {
        leaders.rows.push(profile(rows[i]))
    }
    return ok binary.encode_compact(leaders)
}

// Ranks only move in human-only games, with one team expectation per side.
// A leaver is scored as a loss even if their replacement bot wins.
fun rating_delta(r: &Room, seat, winner: int) -> int {
    if !r.roster.ranked {
        return 0
    }
    gap := 0
    for i in 0..6 {
        gap += i % 2 == seat % 2 ? -r.ratings[i] : r.ratings[i]
    }
    expected := 1.0 / (1.0 + math.pow(f64(10), f64(gap) / 1200.0))
    score := r.left[seat] ? 0.0 : winner < 0 ? 0.5 : winner == seat % 2 ? 1.0 : 0.0
    return int(math.round((score - expected) * 32.0))
}

// A disconnected player's stand-in can defend the lane, but its kills and
// deaths do not belong to the human's persistent profile.
fun credit(r: *Room, result: &arena.Result) {
    for i in 0..arena.SEATS {
        if (r.online & (1 << i)) == 0 || result.handover[i] == arena.AUTOPILOT {
            r.bot_kills[i] += math.max(0, result.kills[i] - r.previous_kills[i])
            r.bot_deaths[i] += math.max(0, result.deaths[i] - r.previous_deaths[i])
        }
        r.previous_kills[i] = result.kills[i]
        r.previous_deaths[i] = result.deaths[i]
    }
}

fun finish(db: *Database, r: &Room, result: &arena.Result) -> int[6] or string {
    grants: int[6]
    storage
        .transaction_with(db, *grants, (tx, output) -> {
            for i, p in &r.roster.players {
                if p.id == 0 {
                    continue
                }
                key := "{r.key}:{p.id}"
                if tx.results
                    .any(row -> row.key == &key)? {
                    continue
                }
                win := result.winner == i % 2 && !r.left[i]
                delta := rating_delta(r, i, result.winner)
                outcome := win ? 1 : result.winner < 0 && !r.left[i] ? 0 : -1
                kills := math.max(0, result.kills[i] - r.bot_kills[i])
                deaths := math.max(0, result.deaths[i] - r.bot_deaths[i])
                id := tx.results.count()? == 0 ? 1 : tx.results
                    .max(row -> row.id)? + 1
                tx.results.insert(ResultRow{id: id, key: key, player: p.id, arena: r.roster.map_id, ranked: r.roster.ranked ? 1 : 0, outcome: outcome, kills: kills, deaths: deaths, delta: delta})?
                tx.players
                    .update(p.id, row -> {
                        row.rating = math.max(0, row.rating + delta)
                        row.played += r.left[i] ? 0 : 1
                        row.wins += win ? 1 : 0
                        row.kills += kills
                        row.deaths += deaths
                    })?
                if r.collections && !r.left[i] {
                    // A transaction has its own schema and session.
                    child := tx.clone()
                    balance := collection(*child, p.id)?
                    output[i] = math.min(100000000 - balance.coins, arena.reward(r.roster.ranked))
                    grant := output[i]
                    tx.collections
                        .update(p.id, row -> {
                            row.coins += grant
                            row.revision += 1
                        })?
                }
            }
        })?
    return ok grants
}
