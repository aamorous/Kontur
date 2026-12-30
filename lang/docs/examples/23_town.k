// town.k — маленькая игра «Городок»: герои, лавка, враги, задания, чат, сохранение.
// Строки и структуры из строк/чисел — независимые значения; контейнеры и
// структуры с ними перемещаются, их копия — .clone(). Читающий параметр не
// копирует память, а локальный вид требует view. Последнее использование
// позволяет компилятору устранить копию;
// remove у списка вынимает элемент, .take() оставляет на месте пустое значение.
import "std:fmt"
import "std:json"
import "std:math"
import "std:rand"
import "std:strings"
import "std:temp"

// --- типы ---------------------------------------------------------------------------

enum Kind {
    Weapon,
    Armor,
    Potion,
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
    kills: map[string, int]           // кого сколько побил: имя врага → число
}

struct Enemy {
    name: string
    hp: int
    damage: int
    loot: list[Item]
}

struct Quest {
    title: string
    target: string                    // кого побить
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
    Hit,
    Heal,
    Say
}

struct Town {
    heroes: list[Hero]
    shop: list[Item]               // что продаёт лавка (образцы)
    enemies: pool[Enemy]
    quests: list[Quest]
    chat: list[string]
    events: list[Event]
    day: int
}

// --- чат -----------------------------------------------------------------------------

// Журнал берёт вид (строку с {x}, литерал, чужое имя) и копирует его сам — в одном
// месте, а не у каждого, кто пишет в чат.
fun log(t: *Town, line: &string) {
    t.chat.push(line.clone())      // КОПИЯ: журналу — своя строка
    if t.chat.len > 10 {
        _ = t.chat.remove(0)           // самая старая уходит и освобождается
    }
}

// --- лавка ---------------------------------------------------------------------------

fun stock(t: *Town) {
    // литералы — ничьи: ни одной копии
    t.shop.push({name: "Меч", kind: Kind.Weapon, power: 7, price: 40})
    t.shop.push({name: "Кольчуга", kind: Kind.Armor, power: 4, price: 55})
    t.shop.push({name: "Зелье", kind: Kind.Potion, power: 15, price: 10})
}

fun find_item(items: &list[Item], name: &string) -> int? {
    for i, it in &items {                       // it — вид: без копии
        if it.name == name {
            return i
        }
    }
    return none
}

// Покупка: образец остаётся в лавке, герою — своя вещь.
fun buy(t: *Town, hero: int, what: &string) -> void or string {
    i := find_item(t.shop, what) or -1
    if i < 0 {
        return fail "в лавке нет «{what}»"
    }
    price := t.shop[i].price
    if t.heroes[hero].gold < price {
        return fail "{t.heroes[hero].name}: на «{what}» не хватает {price - t.heroes[hero].gold} золота"
    }
    t.heroes[hero].gold -= price
    t.heroes[hero].bag.push(t.shop[i].clone())         // КОПИЯ: образец — лавки, вещь — героя
    log(*t, "{t.heroes[hero].name} купил «{what}»")
    return ok
}

// Продажа: вещь уходит из сумки целиком.
fun sell(t: *Town, hero: int, slot: int) {
    if slot >= t.heroes[hero].bag.len {
        return
    }
    it := t.heroes[hero].bag.remove(slot)      // ВЫНУЛИ: без копии
    t.heroes[hero].gold += it.price / 2
    log(*t, "{t.heroes[hero].name} продал «{it.name}» за {it.price / 2}")
}                                              // it освобождается здесь

// --- герои ---------------------------------------------------------------------------

// Новый герой: имя — своё (own), титул — литерал.
fun recruit(t: *Town, name: string, rank: int) {
    title := "новобранец"
    if rank >= 3 {
        title = "витязь"
    } else if rank >= 2 {
        title = "дружинник"
    }
    log(*t, "В городок пришёл {name}, {title}")
    hp := 30 + rank * 10
    h: Hero = {name: name, title: (title).clone(), hp: hp, max_hp: hp, gold: 60}
    // name ушло в героя (последнее использование), title — литерал: без копий
    t.heroes.push(h)                           // h — последний раз: перемещение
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

// Выпить первое зелье из сумки: false — зелий нет.
fun drink(t: *Town, hero: int) -> bool {
    at := find_kind(t.heroes[hero].bag, Kind.Potion) or return false
    if h := *t.heroes.get(hero) {
        potion := h.bag.remove(at)             // ВЫНУЛИ: без копии
        h.hp = math.min(h.max_hp, h.hp + potion.power)
        t.events.push(Heal{who: h.name.clone(), amount: potion.power})
        // ↑ КОПИЯ: имя остаётся у героя, у события — своё
    }
    return true
}

// --- враги ---------------------------------------------------------------------------

// Образцы врагов: из них делаются настоящие — каждому своё имя и своя добыча.
struct Template {
    name: string
    hp, damage: int
    drop: Item
}

fun templates() -> list[Template] {
    out: list[Template]
    out.push({name: "Волк", hp: 12, damage: 3, drop: {name: "Шкура", kind: Kind.Junk, price: 6}})
    out.push({name: "Разбойник", hp: 20, damage: 5, drop: {name: "Кинжал", kind: Kind.Weapon, power: 4, price: 18}})
    out.push({name: "Леший", hp: 35, damage: 7, drop: {name: "Зелье", kind: Kind.Potion, power: 15, price: 10}})
    return out                                 // результат уходит наверх целиком
}

fun spawn(t: *Town, tpl: &Template, n: int) -> handle[Enemy] {
    e: Enemy = {name: tpl.name.clone(), hp: tpl.hp, damage: tpl.damage}   // КОПИЯ: образец остаётся
    if n % 2 == 0 {
        e.loot.push(tpl.drop.clone())          // КОПИЯ: у образца добыча своя
    }
    h := t.enemies.add(e)                      // e — последний раз: перемещение
    log(*t, "Из леса вышел {tpl.name}")
    return h
}

// --- бой -----------------------------------------------------------------------------

fun fight(t: *Town, hero: int, foe: &handle[Enemy], r: *rand.Rand) {
    for round in 0..10 {
        if !t.enemies.has(foe) {
            return
        }
        hit := attack_power(t.heroes[hero]) + rand.range(*r, 0, 3)
        t.enemies[foe].hp -= hit
        t.events.push(Hit{who: t.enemies[foe].name.clone(), amount: hit})   // КОПИЯ имени врага
        if t.enemies[foe].hp <= 0 {
            win(*t, hero, foe)
            return
        }
        dmg := t.enemies[foe].damage
        t.heroes[hero].hp -= dmg
        t.events.push(Hit{who: t.heroes[hero].name.clone(), amount: dmg})  // КОПИЯ имени героя
        if t.heroes[hero].hp < t.heroes[hero].max_hp / 3 && !drink(*t, hero) {
            log(*t, "{t.heroes[hero].name} отступает (hp {t.heroes[hero].hp})")
            return
        }
    }
}

fun win(t: *Town, hero: int, foe: &handle[Enemy]) {
    // Враг уходит из пула целиком: его добыча — герою, без копий
    e := t.enemies[foe].take()                 // ЗАБРАЛИ: на месте — пустой враг
    t.enemies.remove(foe)
    t.heroes[hero].kills[e.name] += 1          // ключ: map копирует его себе только при первом разе
    for {
        it := e.loot.pop() or break            // ВЫНУЛИ из добычи врага
        t.heroes[hero].bag.push(it)            // и перемещение герою — без копий
    }
    log(*t, "{t.heroes[hero].name} победил: {e.name}")
    progress(*t, hero, e.name)                 // e.name — вид: progress только читает
}

// --- задания -------------------------------------------------------------------------

fun give_quest(t: *Town, title: &string, target: &string, need: int, gold: int, reward: Item) {
    q: Quest = {title: title.clone(), target: target.clone(), need: need, reward_gold: gold}
    // ↑ КОПИИ: title и target — виды (чьи — не знаем), заданию нужны свои
    q.reward.push(reward)                      // own — уже своя: перемещение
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
            it := q.reward.pop() or break      // награда уходит герою — без копий
            t.heroes[hero].bag.push(it)
        }
        t.events.push(Say{who: "Староста", text: "{t.heroes[hero].name} выполнил «{q.title}»".clone()})
        // ↑ КОПИЯ: текст из temp в событие (who — литерал, ничей)
    }
}

// --- события и кадр ------------------------------------------------------------------

// Все события кадра — в журнал; сам список событий забираем целиком.
fun flush(t: *Town) {
    evs := t.events.take()                     // ЗАБРАЛИ: t.events пуст, новые копятся заново
    for ev in &evs {
        switch v in ev {
        case Hit:
            log(*t, "  удар по {v.who}: {v.amount}")
        case Heal:
            log(*t, "  {v.who} лечится на {v.amount}")
        case Say:
            log(*t, "  {v.who}: {v.text}")
        }
    }
}

// Строка для экрана — без копий вовсе: печатаем прямо из temp, она живёт до конца кадра.
fun show_hud(h: &Hero) {
    fmt.println("{h.name} ({h.title}) hp {h.hp}/{h.max_hp}, золото {h.gold}, вещей {h.bag.len}")
}

// --- сохранение ----------------------------------------------------------------------

struct Save {
    day: int
    heroes: list[Hero]
}

fun save(t: &Town) -> string {
    s: Save = {day: t.day, heroes: t.heroes.clone()}   // КОПИЯ всех героев: город живёт дальше
    return json.encode(s)
}

fun load(text: &string) -> Save or string {
    s: Save
    switch e in json.decode(text, *s) {
    case fail:

        return fail "сохранение испорчено: {e}"

    case ok:
    }

    return ok s
}

// --- игра ----------------------------------------------------------------------------

fun main() {
    t: Town
    r := rand.make(42)
    stock(*t)

    // Список героев как из файла: куски строки — виды, герою нужна своя — .clone()
    roster := "Добрыня;3\nАлёша;2\nМитя;1"
    for line in &roster.lines() {               // по строкам (for c in roster — по буквам)
        parts := line.split(";")
        rank := parts[1].parse_int() or 1            // не число — 1
        recruit(*t, parts[0].clone(), rank)          // КОПИЯ: кусок строки → своё имя героя
    }

    champion := t.heroes[0].name.clone()       // КОПИЯ: имя остаётся и у героя

    wants: list[string] = {"Меч", "Зелье", "Кольчуга", "Лук"}
    for i, w in &wants {
        switch e in buy(*t, math.min(i, t.heroes.len - 1), w) {
        case fail:

            log(*t, "{e}")

        case ok:
        }
    }

    give_quest(*t, "Волчья беда", "Волк", 2, 30, {name: "Оберег", kind: Kind.Armor, power: 2, price: 25})
    give_quest(*t, "Лесной хозяин", "Леший", 1, 80, {name: "Посох", kind: Kind.Weapon, power: 9, price: 60})

    tpls := templates()
    for day in 1..4 {
        t.day = day
        log(*t, "— день {day} —")
        for i in 0..3 {
            n := rand.range(*r, 0, tpls.len)
            foe := spawn(*t, tpls[n], day + i)  // tpls[n] — вид на образец: без копии
            fight(*t, i % t.heroes.len, foe, *r)
            flush(*t)
        }
        for h in &t.heroes {
            show_hud(h)
        }
        temp.reset()                            // конец кадра: вся temp-память разом
    }

    sell(*t, 0, 0)
    flush(*t)

    fmt.println("--- журнал (последние {t.chat.len}) ---")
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

        fmt.println("--- сохранено: день {back.day}, героев {back.heroes.len}, первый — {back.heroes[0].name}")
        done := 0
        for q in &t.quests {
            if q.done {
                done += 1
            }
        }
        fmt.println("чемпион: {champion}; заданий выполнено {done} из {t.quests.len}; врагов в лесу {t.enemies.len}")
    }
}
// Вывод:
// Добрыня (витязь) hp 55/60, золото 20, вещей 1
// Алёша (дружинник) hp 9/50, золото 50, вещей 0
// Митя (новобранец) hp 12/40, золото 5, вещей 1
// Добрыня (витязь) hp 34/60, золото 100, вещей 3
// Алёша (дружинник) hp 6/50, золото 50, вещей 0
// Митя (новобранец) hp 9/40, золото 5, вещей 1
// Добрыня (витязь) hp 34/60, золото 100, вещей 3
// Алёша (дружинник) hp 1/50, золото 50, вещей 0
// Митя (новобранец) hp 6/40, золото 5, вещей 1
// --- журнал (последние 10) ---
//   удар по Волк: 14
// Из леса вышел Разбойник
// Алёша отступает (hp 1)
//   удар по Разбойник: 5
//   удар по Алёша: 5
// Из леса вышел Волк
// Митя отступает (hp 6)
//   удар по Волк: 5
//   удар по Митя: 3
// Добрыня продал «Меч» за 20
// --- сохранено: день 3, героев 3, первый — Добрыня
// чемпион: Добрыня; заданий выполнено 1 из 2; врагов в лесу 6
