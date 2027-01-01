// Async purchases: explicit context and durable ledger callback. The store may
// repeat receipts; entitlement delivery and finish are separate operations.
package pay

import "std:strings"
import "std:crypto"

pub enum Store {
    None
    Test
    Google
    RuStore
    Huawei
    Apple
    Yandex
    Facebook
}

pub enum Kind {
    Bought
    Pending
    Canceled
    Failed
    Owned
}

pub struct Product {
    pub id, title, description, price, currency: string
    pub price_micros: i64
}

pub struct Event {
    pub kind: Kind
    pub again: bool
    pub product, token, order, signature, message: string
}

pub struct Receipt {
    pub key: string
    pub owned: bool
}

pub struct Ledger {
    pub version: int
    pub cursor: int
    pub receipts: list[Receipt]
}

pub struct Transport {
    pub store: Store
    pub start: (fun() -> void or string)?
    pub products: (fun(&string) -> void or string)?
    pub buy: (fun(&string) -> void or string)?
    pub finish: (fun(&string, bool) -> void or string)?
    pub restore: (fun() -> void or string)?
    pub next: (fun() -> string?)?
}

pub struct TestState {
    pub nonce: string
    pub serial: int
    pub owned: list[Event]
}

pub struct Context {
    busy: bool
    simulated: bool
    native_google: bool
    test_state: TestState
    transport: Transport
    commit: (fun(&Ledger) -> void or string)?
    ledger: Ledger
    products: map[string, Product]
    events: list[Event]
    given: map[string, bool]
    ready: int
    restore: bool
}

@drop
file fun release(c: *Context) {}

pub fun open(transport: &Transport, commit: &(fun(&Ledger) -> void or string)? = none, ledger: Ledger = {}) -> Context or string {
    if (ledger.version == 0 && ledger.receipts.len != 0) || (ledger.version != 0 && ledger.version != 1) {
        return fail "pay: неизвестная версия ledger"
    }
    if ledger.receipts.len > 512 || ledger.cursor < 0 || ledger.cursor >= 512 {
        return fail "pay: повреждён ledger"
    }
    seen: map[string, bool]
    for receipt in &ledger.receipts {
        if receipt.key.len != 64 || seen.has(receipt.key) {
            return fail "pay: повреждён ключ ledger"
        }
        for c in &receipt.key {
            if !((c >= 48 && c <= 57) || (c >= 97 && c <= 102)) {
                return fail "pay: ключ ledger не SHA256"
            }
        }
        seen[receipt.key] = true
    }
    if transport.store != Store.None && commit == none {
        return fail "pay: требуется сохранение ledger перед finish"
    }
    c: Context = {transport: transport, commit: commit, ledger: ledger, ready: transport.store == Store.None ? -1 : 0}
    c.events.reserve(64)
    c.given.reserve(64)
    c.products.reserve(32)
    if start := transport.start {
        start()?
    }
    return ok c
}

pub fun store(c: &Context) -> Store {
    return c.transport.store
}

pub fun ready(c: &Context) -> int {
    return c.ready
}

pub fun ledger(c: &Context) -> Ledger {
    return c.ledger.clone()
}

file fun fields(line: &string) -> string[7] {
    result: string[7]
    start := 0
    field := 0
    for i, byte in &line {
        if byte == 9 && field < 6 {
            result[field] = (line[start..i]).clone()
            field += 1
            start = i + 1
        }
    }
    result[field] = (line[start..]).clone()
    return result
}

// Transport adapters may feed a line directly. Bounded queues fail explicitly;
// they never silently discard a receipt or synthesize a successful purchase.
pub fun absorb(c: *Context, line: &string) -> void or string {
    if c.busy {
        return fail "pay: вызов из callback во время обработки receipt"
    }
    if line.len > 16384 {
        return fail "pay: ответ магазина больше 16 KiB"
    }
    f := fields(line)
    switch f[0] {
    case "READY":
        c.ready = 1
        if c.restore {
            if restore := c.transport.restore {
                restore()?
            }
            c.restore = false
        }
    case "UNAVAILABLE":
        c.ready = -1
    case "PRODUCT":
        if f[1] == "" {
            return fail "pay: товар без id"
        }
        micros := strings.parse_int(f[4])?
        if micros < 0 {
            return fail "pay: отрицательная цена"
        }
        if !c.products.has(f[1]) && c.products.len >= 4096 {
            return fail "pay: больше 4096 товаров"
        }
        c.products[f[1]] = {id: (f[1]).clone(), title: (f[2]).clone(), price: (f[3]).clone(), price_micros: micros, currency: (f[5]).clone(), description: (f[6]).clone()}
    case "BOUGHT", "OWNED", "PENDING", "CANCELED", "FAILED":
        if c.events.len >= 1024 {
            return fail "pay: очередь событий заполнена; обработайте next"
        }
        event: Event = {product: (f[1]).clone()}
        switch f[0] {
        case "BOUGHT":
            event.kind = Kind.Bought
        case "OWNED":
            event.kind = Kind.Owned
        case "PENDING":
            event.kind = Kind.Pending
        case "CANCELED":
            event.kind = Kind.Canceled
        case "FAILED":
            event.kind = Kind.Failed
        }
        if event.kind == Kind.Failed {
            event.message = (f[2]).clone()
        }
        else {
            event.token = (f[2]).clone()
            event.order = (f[3]).clone()
            event.signature = (f[4]).clone()
        }
        if (event.kind == Kind.Bought || event.kind == Kind.Owned) && (event.product == "" || event.token == "") {
            return fail "pay: покупка без товара или token"
        }
        c.events.push(event)
    case "":
        return ok
    default:
        return fail "pay: неизвестный ответ магазина {f[0]}"
    }
    return ok
}

pub fun pump(c: *Context, budget: int = 64) -> void or string {
    if c.busy {
        return fail "pay: вызов pump из callback"
    }
    if budget < 1 || budget > 1024 {
        return fail "pay: бюджет от 1 до 1024"
    }
    if pull := c.transport.next {
        for i in 0..budget {
            if c.events.len >= 1024 {
                break
            }
            line := pull() or break
            absorb(*c, &line)?
        }
    }
    return ok
}

pub fun products(c: *Context, ids: &list[string]) -> void or string {
    if c.busy {
        return fail "pay: вызов из callback во время обработки receipt"
    }
    if c.transport.store == Store.None {
        return fail "pay: магазин выключен"
    }
    if c.simulated {
        for id in &ids {
            if !valid_id(id) {
                return fail "pay: неверный id товара"
            }
            absorb(*c, "PRODUCT\t{id}\t{id}\t0.99 TEST\t990000\tTEST\tpretend product")?
        }
        return ok
    }
    text: string
    for id in &ids {
        if !valid_id(id) {
            return fail "pay: неверный id товара"
        }
        if text.len + id.len + 1 > 16384 {
            return fail "pay: список товаров больше 16 KiB"
        }
        if text.len > 0 {
            text.push(u8(10))
        }
        text.push(id)
    }
    if request := c.transport.products {
        return request(&text)
    }
    return fail "pay: каталог не поддерживается"
}

pub fun product(c: &Context, id: &string) -> Product? {
    if value := (c.products.get(id)).clone() {
        return value.clone()
    }
    return none
}

file fun valid_id(id: &string) -> bool {
    if id == "" || id.len > 1024 {
        return false
    }
    for byte in &id {
        if byte < 32 || byte == 127 {
            return false
        }
    }
    return true
}

pub fun buy(c: *Context, id: &string) -> void or string {
    return request_purchase(*c, id, "")
}

pub fun buy_for(c: *Context, id, account: &string) -> void or string {
    if account.len != 64 {
        return fail "pay: аккаунт должен содержать 64 строчных hex-символа"
    }
    for byte in &account {
        if !((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)) {
            return fail "pay: аккаунт должен содержать 64 строчных hex-символа"
        }
    }
    for byte in &id {
        if !((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 122) || byte == 46 || byte == 95) {
            return fail "pay: неверный id товара Google Play"
        }
    }
    if !c.simulated && !c.native_google {
        return fail "pay: покупка с аккаунтом поддерживается только в Google Play и test_open"
    }
    return request_purchase(*c, id, account)
}

file fun request_purchase(c: *Context, id, account: &string) -> void or string {
    if c.busy {
        return fail "pay: вызов из callback во время обработки receipt"
    }
    if !valid_id(id) {
        return fail "pay: неверный id товара"
    }
    if c.ready != 1 {
        return fail "pay: магазин ещё не готов"
    }
    if c.simulated {
        if c.test_state.owned.len >= 512 || c.events.len >= 1024 || c.test_state.serial == 9223372036854775807 {
            return fail "pay: тестовый магазин заполнен"
        }
        c.test_state.serial += 1
        token := "test-{c.test_state.nonce}-{c.test_state.serial}".clone()
        receipt: Event = {kind: Kind.Bought, product: (id).clone(), token: (token).clone(), order: token}
        c.test_state.owned.push(receipt.clone())
        c.events.push(receipt)
        return ok
    }
    if account != "" {
        return wire_buy_for(id, account)
    }
    if purchase := c.transport.buy {
        return purchase(id)
    }
    return fail "pay: покупка не поддерживается"
}

pub fun restore(c: *Context) -> void or string {
    if c.busy {
        return fail "pay: вызов из callback во время обработки receipt"
    }
    if c.simulated {
        if c.events.len + c.test_state.owned.len > 1024 {
            return fail "pay: очередь событий заполнена"
        }
        for purchase in &c.test_state.owned {
            event := purchase.clone()
            event.kind = Kind.Owned
            c.events.push(event)
        }
        return ok
    }
    if c.ready < 0 {
        return fail "pay: магазин недоступен"
    }
    if c.ready == 0 {
        c.restore = true
        return ok
    }
    if request := c.transport.restore {
        return request()
    }
    return fail "pay: восстановление не поддерживается"
}

file fun key(c: &Context, token, order: &string) -> string {
    identity := c.transport.store == Store.Apple && order != "" ? order : token
    return crypto.hex(crypto.sha256("{int(c.transport.store)}:{identity}"))
}

file fun recorded(c: &Context, identity: &string) -> int {
    for i, receipt in &c.ledger.receipts {
        if receipt.key == identity {
            return i
        }
    }
    return -1
}

pub fun next(c: *Context) -> Event ? or string {
    if c.busy {
        return fail "pay: повторный вход в next/finish"
    }
    c.busy = true
    defer {
        c.busy = false
    }
    for c.events.len > 0 {
        event := c.events[0].clone()
        if event.kind != Kind.Bought && event.kind != Kind.Owned {
            _ = c.events.remove(0)
            return ok event
        }
        identity := key(c, event.token, event.order)
        if c.given.has(identity) {
            _ = c.events.remove(0)
            continue
        }
        index := recorded(c, &identity)
        if index >= 0 {
            was_owned := c.ledger.receipts[index].owned
            switch failure in store_finish(*c, event.token, !was_owned) {
            case fail:

                return fail failure

            case ok:
            }

            if !was_owned {
                _ = c.events.remove(0)
                continue
            }
            event.again = true
        }
        if c.given.len >= 4096 {
            return fail "pay: больше 4096 незавершённых покупок"
        }
        c.given[identity] = true
        _ = c.events.remove(0)
        return ok event
    }
    return ok none
}

// Commit first; on any error leave the old ledger and given set unchanged.
// After a successful commit it is safe to retry an interrupted store finish.
pub fun finish(c: *Context, event: &Event, consume: bool) -> void or string {
    if c.busy {
        return fail "pay: повторный вход в next/finish"
    }
    c.busy = true
    defer {
        c.busy = false
    }
    if (event.kind != Kind.Bought && event.kind != Kind.Owned) || event.token == "" {
        return fail "pay: finish требует купленный receipt"
    }
    identity := key(c, event.token, event.order)
    index := recorded(c, &identity)
    if index >= 0 && c.ledger.receipts[index].owned != !consume {
        return fail "pay: уже завершённую покупку нельзя сделать consumable/nonconsumable"
    }
    if index < 0 {
        if !c.given.has(identity) {
            return fail "pay: receipt не был передан этому контексту"
        }
        updated := c.ledger.clone()
        updated.version = 1
        if updated.receipts.len < 512 {
            updated.receipts.push({key: (identity).clone(), owned:!consume})
        }
        else {
            updated.receipts[updated.cursor] = {key: (identity).clone(), owned:!consume}
        }
        updated.cursor = (updated.cursor + 1) % 512
        persist := c.commit or return fail "pay: нет сохранения ledger"
        persist(&updated)?
        c.ledger = updated
    }
    c.given.remove(identity)
    return store_finish(*c, event.token, consume)
}

file fun store_finish(c: *Context, token: &string, consume: bool) -> void or string {
    if c.simulated {
        if consume {
            index := -1
            for i, purchase in &c.test_state.owned {
                if purchase.token == token {
                    index = i
                    break
                }
            }
            if index >= 0 {
                _ = c.test_state.owned.remove(index)
            }
        }
        return ok
    }
    if complete := c.transport.finish {
        return complete(token, consume)
    }
    return fail "pay: магазин не поддерживает finish"
}

// No money or SDK. Snapshot both ledger and test_state when testing restart.
pub fun test_open(commit: fun(&Ledger) -> void or string, ledger: Ledger = {}, state: TestState = {}) -> Context or string {
    if state.serial < 0 || state.owned.len > 512 || state.nonce.len > 64 {
        return fail "pay: повреждён test store"
    }
    if state.nonce == "" {
        state.nonce = crypto.hex(crypto.random(16))
    }
    if !valid_id(state.nonce) {
        return fail "pay: неверный test nonce"
    }
    seen: map[string, bool]
    for event in &state.owned {
        if event.token == "" || event.product == "" || seen.has(event.token) {
            return fail "pay: повреждён test receipt"
        }
        seen[event.token] = true
    }
    c := open({store: Store.Test}, commit, ledger)?
    c.simulated = true
    c.ready = 1
    c.test_state = state
    return ok c
}

pub fun test_state(c: &Context) -> TestState {
    return c.test_state.clone()
}
