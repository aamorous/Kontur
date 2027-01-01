package pay

import bridge "./native.h"

when build.os == "android" {
    import android "../../../platform/android/jni.h"
}
file wire_buffer: u8[16385]
file wire_connected: bool

// One platform store connection per process. None/custom transports don't load
// a store SDK, make requests or use this global wire state.
pub fun connect(store: &Store, commit: fun(&Ledger) -> void or string, ledger: Ledger = {}) -> Context or string {
    if wire_connected {
        return fail "pay: native магазин уже подключён"
    }
    if store == Store.None || store == Store.Test {
        return fail "pay: connect требует native магазин"
    }
    c := open({store: store, products: wire_products, buy: wire_buy, finish: wire_finish, restore: wire_restore, next: wire_next}, commit, ledger)?
    unsafe {
        if bridge.kp_start(int(store)) == 0 {
            return fail "pay: магазин отсутствует на платформе или в сборке"
        }
    }
    wire_connected = true
    when build.os == "android" {
        c.native_google = store == Store.Google
    }
    return ok c
}

file fun wire_products(ids: &string) -> void or string {
    unsafe {
        if bridge.kp_call(1, ptr[u8](ids), ids.len, 0) < 0 {
            return fail "pay: ошибка каталога"
        }
    }
    return ok
}

file fun wire_buy(id: &string) -> void or string {
    unsafe {
        if bridge.kp_call(2, ptr[u8](id), id.len, 0) < 0 {
            return fail "pay: ошибка покупки"
        }
    }
    return ok
}

fun wire_buy_for(id, account: &string) -> void or string {
    when build.os == "android" {
        request := "{id}\t{account}"
        unsafe {
            if bridge.kp_call(6, ptr[u8](request), request.len, 0) >= 0 {
                return ok
            }
        }
    }
    return fail "pay: ошибка покупки с аккаунтом"
}

file fun wire_finish(token: &string, consume: bool) -> void or string {
    unsafe {
        if bridge.kp_call(3, ptr[u8](token), token.len, consume ? 1 : 0) < 0 {
            return fail "pay: ошибка подтверждения"
        }
    }
    return ok
}

file fun wire_restore() -> void or string {
    unsafe {
        if bridge.kp_call(4, {}, 0, 0) < 0 {
            return fail "pay: ошибка восстановления"
        }
    }
    return ok
}

file fun wire_next() -> string? {
    unsafe {
        n := int(bridge.kp_next(addr(wire_buffer[0]), 16385))
        if n < 0 {
            return none
        }
        if n > 16384 {
            return "UNAVAILABLE\tответ магазина больше 16 KiB"
        }
        out: string
        out.reserve(n)
        for i in 0..n {
            out.push(wire_buffer[i])
        }
        return out
    }
}
