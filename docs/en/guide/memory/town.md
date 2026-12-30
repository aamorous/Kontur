## Example game · Tiny Town

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#town) · [All chapters](../../doc.md)

This complete game brings together inventories, a shop, enemies in a `pool`, battles, quests, chat, a union and JSON saves. Each explicit `.clone()` marks a requested copy. Save the program as `town.k` and run `kontur check town.k --copies` to find additional copies made by the compiler.

```k run
// town.k · Tiny Town
// Owned strings and values containing them move.
// Use .clone() to request a copy and & to borrow.
// Removing or taking an element transfers ownership.
import "std:fmt"
import "std:json"
import "std:math"
import "std:rand"
import "std:strings"
import "std:temp"

// Types

enum Kind {
    Weapon
    Armor
    Potion
    Junk
}

struct Item {
    name: string
    kind: Kind
    power: int
    price: int
}

struct Hero {
    name: string
    title: string
    hp, max_hp: int
    gold: int
    bag: list[Item]
    kills: map[string, int]           // enemy name to defeat count
}

struct Enemy {
    name: string
    hp: int
    damage: int
    loot: list[Item]
}

struct Quest {
    title: string
    target: string                    // enemy to defeat
    need: int
    reward_gold: int
    reward: list[Item]
    done: bool
}

struct Hit {
    who: string
    amount: int
}

struct Heal {
    who: string
    amount: int
}

struct Say {
    who: string
    text: string
}

union Event {
    Hit
    Heal
    Say
}

struct Town {
    heroes: list[Hero]
    shop: list[Item]               // item templates
    enemies: pool[Enemy]
    quests: list[Quest]
    chat: list[string]
    events: list[Event]
    day: int
}

// Chat

// The log accepts borrowed text and makes one owned copy here.

fun log(t: *Town, line: &string) {
    t.chat.push(line.clone())      // keep an independent line
    if t.chat.len > 10 {
        _ = t.chat.remove(0)       // discard the oldest entry
    }
}

// Shop

fun stock(t: *Town) {
    // String literals have static storage.
    t.shop.push({name: "Sword", kind: Kind.Weapon, power: 7, price: 40})
    t.shop.push({name: "Mail", kind: Kind.Armor, power: 4, price: 55})
    t.shop.push({name: "Potion", kind: Kind.Potion, power: 15, price: 10})
}

fun find_item(items: &list[Item], name: &string) -> int? {
    for i, it in &items {                       // borrow the item
        if it.name == name {
            return i
        }
    }
    return none
}

// The shop keeps the template and the hero owns the purchased item.
fun buy(t: *Town, hero: int, what: &string) -> void or string {
    i := find_item(t.shop, what) or -1
    if i < 0 {
        return fail "The shop does not sell {what}"
    }
    price := t.shop[i].price
    if t.heroes[hero].gold < price {
        return fail "{t.heroes[hero].name} needs {price - t.heroes[hero].gold} more gold for {what}"
    }
    t.heroes[hero].gold -= price
    t.heroes[hero].bag.push(t.shop[i].clone())         // copy the template into the bag
    log(*t, "{t.heroes[hero].name} bought {what}")
    return ok
}

// Move the sold item out of the bag.
fun sell(t: *Town, hero: int, slot: int) {
    if slot >= t.heroes[hero].bag.len {
        return
    }
    it := t.heroes[hero].bag.remove(slot)      // remove without copying
    t.heroes[hero].gold += it.price / 2
    log(*t, "{t.heroes[hero].name} sold {it.name} for {it.price / 2}")
}                                              // it is released here

// Heroes

// The name comes in by value. The title is a literal.
fun recruit(t: *Town, name: string, rank: int) {
    title := "recruit"
    if rank >= 3 {
        title = "knight"
    } else if rank >= 2 {
        title = "guard"
    }
    log(*t, "{name}, a {title}, arrived in town")
    hp := 30 + rank * 10
    h: Hero = {name: name, title: (title).clone(), hp: hp, max_hp: hp, gold: 60}
    // The name moved into the hero at its last use.
    t.heroes.push(h)                           // move h into the list
}

fun best_weapon(h: &Hero) -> int? {
    best := -1
    for i, it in &h.bag {
        if it.kind == Kind.Weapon && (best < 0 || it.power > h.bag[best].power) {
            best = i
        }
    }
    if best < 0 {
        return none
    }
    return best
}

fun attack_power(h: &Hero) -> int {
    if i := best_weapon(h) {
        return 3 + h.bag[i].power
    }
    return 3
}

fun find_kind(bag: &list[Item], k: &Kind) -> int? {
    for i, it in &bag {
        if it.kind == k {
            return i
        }
    }
    return none
}

// Drink the first potion in the bag, returning false if none remain.
fun drink(t: *Town, hero: int) -> bool {
    at := find_kind(t.heroes[hero].bag, Kind.Potion) or return false
    if h := *t.heroes.get(hero) {
        potion := h.bag.remove(at)             // remove without copying
        h.hp = math.min(h.max_hp, h.hp + potion.power)
        t.events.push(Heal{who: h.name.clone(), amount: potion.power})
        // The event gets a separate copy of the hero's name.
    }
    return true
}

// Enemies

// Each enemy spawned from a template owns its name and loot.
struct Template {
    name: string
    hp, damage: int
    drop: Item
}

fun templates() -> list[Template] {
    out: list[Template]
    out.push({name: "Wolf", hp: 12, damage: 3, drop: {name: "Hide", kind: Kind.Junk, price: 6}})
    out.push({name: "Bandit", hp: 20, damage: 5, drop: {name: "Dagger", kind: Kind.Weapon, power: 4, price: 18}})
    out.push({name: "Forest spirit", hp: 35, damage: 7, drop: {name: "Potion", kind: Kind.Potion, power: 15, price: 10}})
    return out                                 // transfer the entire list
}

fun spawn(t: *Town, tpl: &Template, n: int) -> handle[Enemy] {
    e: Enemy = {name: tpl.name.clone(), hp: tpl.hp, damage: tpl.damage}   // the template keeps its name
    if n % 2 == 0 {
        e.loot.push(tpl.drop.clone())          // copy the loot from the template
    }
    h := t.enemies.add(e)                      // move the enemy into the pool
    log(*t, "{tpl.name} emerged from the forest")
    return h
}

// Combat

fun fight(t: *Town, hero: int, foe: &handle[Enemy], r: *rand.Rand) {
    for round in 0..10 {
        if !t.enemies.has(foe) {
            return
        }
        hit := attack_power(t.heroes[hero]) + rand.range(*r, 0, 3)
        t.enemies[foe].hp -= hit
        t.events.push(Hit{who: t.enemies[foe].name.clone(), amount: hit})   // copy the enemy's name
        if t.enemies[foe].hp <= 0 {
            win(*t, hero, foe)
            return
        }
        dmg := t.enemies[foe].damage
        t.heroes[hero].hp -= dmg
        t.events.push(Hit{who: t.heroes[hero].name.clone(), amount: dmg})  // copy the hero's name
        if t.heroes[hero].hp < t.heroes[hero].max_hp / 3 && !drink(*t, hero) {
            log(*t, "{t.heroes[hero].name} retreats (hp {t.heroes[hero].hp})")
            return
        }
    }
}

fun win(t: *Town, hero: int, foe: &handle[Enemy]) {
    // Remove the enemy and transfer its loot to the hero.
    e := t.enemies[foe].take()                 // an empty enemy remains in the slot
    t.enemies.remove(foe)
    t.heroes[hero].kills[e.name] += 1          // the map copies the key only on first insertion
    for {
        it := e.loot.pop() or break            // take one item
        t.heroes[hero].bag.push(it)            // move it to the hero
    }
    log(*t, "{t.heroes[hero].name} defeated {e.name}")
    progress(*t, hero, e.name)                 // progress only reads the name
}

// Quests

fun give_quest(t: *Town, title: &string, target: &string, need: int, gold: int, reward: Item) {
    q: Quest = {title: title.clone(), target: target.clone(), need: need, reward_gold: gold}
    // Borrowed arguments become owned quest fields.
    q.reward.push(reward)                      // transfer the reward
    t.quests.push(q)
}

fun progress(t: *Town, hero: int, killed: &string) {
    for q in *t.quests {
        if q.done || q.target != killed {
            continue
        }
        if (t.heroes[hero].kills.get(killed) or 0) < q.need {
            continue
        }
        q.done = true
        t.heroes[hero].gold += q.reward_gold
        for {
            it := q.reward.pop() or break      // move the reward to the hero
            t.heroes[hero].bag.push(it)
        }
        t.events.push(Say{who: "Elder", text: "{t.heroes[hero].name} completed the quest {q.title}".clone()})
        // copy the temporary message into the event
    }
}

// Events and frames

// Take the entire event list for the current frame and write it to the log.
fun flush(t: *Town) {
    evs := t.events.take()                     // new events go into a fresh list
    for ev in &evs {
        switch v in ev {
        case Hit:
            log(*t, "  hit {v.who} for {v.amount}")
        case Heal:
            log(*t, "  {v.who} recovered {v.amount} hp")
        case Say:
            log(*t, "  {v.who}: {v.text}")
        }
    }
}

// Printing interpolated values writes directly to the output.
fun show_hud(h: &Hero) {
    fmt.println("{h.name} ({h.title}) hp {h.hp}/{h.max_hp}, gold {h.gold}, items {h.bag.len}")
}

// Saving

struct Save {
    day: int
    heroes: list[Hero]
}

fun save(t: &Town) -> string {
    s: Save = {day: t.day, heroes: t.heroes.clone()}   // save a snapshot while the game continues
    return json.encode(s)
}

fun load(text: &string) -> Save or string {
    s: Save
    switch e in json.decode(text, *s) {
    case fail:

        return fail "invalid save: {e}"

    case ok:
        return ok s
    }
}

// Game

fun main() {
    t: Town
    r := rand.make(42)
    stock(*t)

    // The roster supplies text slices. Each hero needs an owned name.
    roster := "Doran;3\nAlex;2\nMilo;1"
    for line in roster.lines() {               // iterate over lines
        parts := line.split(";")
        rank := parts[1].parse_int() or 1            // default to 1 for an invalid number
        recruit(*t, parts[0].clone(), rank)          // make an owned name from a slice
    }

    champion := t.heroes[0].name.clone()       // keep a separate copy of the name

    wants: list[string] = {"Sword", "Potion", "Mail", "Bow"}
    for i, w in &wants {
        switch e in buy(*t, math.min(i, t.heroes.len - 1), w) {
        case fail:

            log(*t, "{e}")

        case ok:
        }
    }

    give_quest(*t, "Wolf trouble", "Wolf", 2, 30, {name: "Charm", kind: Kind.Armor, power: 2, price: 25})
    give_quest(*t, "Keeper of the woods", "Forest spirit", 1, 80, {name: "Staff", kind: Kind.Weapon, power: 9, price: 60})

    tpls := templates()
    for day in 1..4 {
        t.day = day
        log(*t, "— day {day} —")
        for i in 0..3 {
            n := rand.range(*r, 0, tpls.len)
            foe := spawn(*t, tpls[n], day + i)  // borrow an enemy template
            fight(*t, i % t.heroes.len, foe, *r)
            flush(*t)
        }
        for h in &t.heroes {
            show_hud(h)
        }
        temp.reset()                            // release the frame's temporary memory
    }

    sell(*t, 0, 0)
    flush(*t)

    fmt.println("--- log (last {t.chat.len}) ---")
    for line in &t.chat {
        fmt.println("{line}")
    }

    text := save(&t)
    switch result_value in load(&text) {
    case fail:
        e := result_value

        fmt.println("{e}")
        return

    case ok:
        back := result_value
        fmt.println("--- saved day {back.day}, {back.heroes.len} heroes, first hero {back.heroes[0].name}")
        done := 0
        for q in &t.quests {
            if q.done {
                done += 1
            }
        }
        fmt.println("Champion {champion}. Quests {done}/{t.quests.len}. Enemies in the woods {t.enemies.len}.")
    }
}
```
