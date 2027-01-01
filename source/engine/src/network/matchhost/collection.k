package matchhost

import "arena"
import "std:crypto"
import storage "std:db"
import "std:binary"

fun collection(db: *Database, player: int) -> arena.Collection or string {
    if !db.collections.contains(player)? {
        db.collections.insert(CollectionRow{id: player, coins: 120, gift: 1})?
    }
    row := db.collections.get(player)?
    data := arena.Collection{coins: row.coins, owned: row.owned, gift: row.gift, revision: row.revision, equipped: row.equipped}
    if !arena.valid_collection(data) {
        return fail "Invalid collection in storage for player {player}"
    }
    return ok data
}

fun report(p: *Peer, c: &arena.Collection, found: int = 0) {
    send(*p, {kind: arena.Notice.Collection, count: found, data: binary.encode_compact(c)})
}

// Choose with equal probability among the *missing* items. Discarding
// the incomplete range avoids modulo bias when there are 3, 5 or 6 left.
fun draw(c: &arena.Collection) -> int {
    n := arena.remaining(c)
    if n == 0 {
        return -1
    }
    num := 256
    for num >= 256 - 256 % n {
        num = int(crypto.random(1)[0])
    }
    choice := num % n
    for i in 0..arena.STYLES {
        if (c.owned & (1 << i)) == 0 {
            if choice == 0 {
                return i
            }
            choice -= 1
        }
    }
    return -1
}

// An old revision or a double tap can never buy a second chest.
// A successful unlock also equips the new look on its own class.
fun change(c: *arena.Collection, req: &arena.Request) -> int {
    if c.revision != req.revision {
        return -1
    }
    hero, skin := req.hero, req.skin
    price := 0
    free := false
    if req.action == arena.Action.Chest {
        free = c.gift == 1
        price = free ? 0 : arena.CHEST_COST
        if c.coins < price {
            return -1
        }
        i := draw(c)
        if i < 0 {
            return -1
        }
        hero, skin = i / 2, 1 + i % 2
    } else if req.action == arena.Action.Acquire {
        price = arena.LOOK_COST
    } else if req.action != arena.Action.Wear {
        return -1
    }
    unlock := req.action != arena.Action.Wear
    if hero < 0 || hero >= 3 || skin < 0 || skin > 2 || c.coins < price || arena.owns(c, hero, skin) == unlock {
        return -1
    }
    if unlock {
        c.owned |= 1 << (2 * hero + skin - 1)
    }
    if !arena.wear(*c, hero, skin) {
        return -1
    }
    if free {
        c.gift = 0
    }
    c.coins -= price
    c.revision += 1
    return unlock ? 2 * hero + skin : 0
}

fun purchase(db: *Database, p: *Peer, req: &arena.Request) -> void or string {
    if p.room > 0 || p.queued != 0 {
        deny(*p, "Облик можно сменить в лобби")
        return ok
    }
    id := p.player.id
    out: Purchase
    storage
        .transaction_with(db, *out, (tx, output) -> {
            child := tx.clone()
            current := collection(*child, id)?
            output.collection = current
            output.found = change(*output.collection, req)
            if output.found >= 0 {
                value := output.collection
                tx.collections.upsert(CollectionRow{id: id, coins: value.coins, owned: value.owned, gift: value.gift, revision: value.revision, equipped: value.equipped})?
            }
        })?
    if out.found >= 0 {
        report(*p, out.collection, out.found)
    }
    else {
        deny(*p, "Проверьте стоимость и доступные облики")
        report(*p, out.collection)
    }
    return ok
}

struct Purchase {
    collection: arena.Collection
    found: int
}
