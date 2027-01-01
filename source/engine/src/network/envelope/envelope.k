// Small authenticated datagrams for a trusted group. Keys belong to the caller.
// Keep all size checks and packet layout here, use the upstream AEAD directly.
package envelope

import "std:crypto"
import mc "engine:vendor/monocypher/monocypher.h"

const NONCE = 24
const TAG = 16
const OVERHEAD = NONCE + TAG
pub const MAX_BODY = 1160

// A fresh 192-bit nonce is generated for every independent message. The same
// sealed datagram may be sent to multiple members sharing a session key.
pub fun seal(key, message: &string) -> string? {
    if key.len != 32 || message.len < 1 || message.len > MAX_BODY {
        return none
    }
    nonce := crypto.random(NONCE)
    encrypted: u8[MAX_BODY + TAG]
    unsafe {
        mc.crypto_aead_lock(addr(encrypted[0]), addr(encrypted[message.len]), ptr[u8](key), ptr[u8](nonce), {}, 0, ptr[u8](message), u64(message.len))
    }
    result: string
    result.reserve(OVERHEAD + message.len)
    result.push(nonce)
    for i in 0..message.len + TAG {
        result.push(encrypted[i])
    }
    return result
}

// nonce || ciphertext || tag. Never expose tentative plaintext.
pub fun open(key, datagram: &string) -> string? {
    size := datagram.len - OVERHEAD
    if key.len != 32 || size < 1 || size > MAX_BODY {
        return none
    }
    clear: u8[MAX_BODY]
    unsafe {
        data := ptr[u8](datagram)
        if mc.crypto_aead_unlock(addr(clear[0]), addr(data[NONCE + size]), ptr[u8](key), data, {}, 0, addr(data[NONCE]), u64(size)) != 0 {
            return none
        }
    }
    result: string
    result.reserve(size)
    for i in 0..size {
        result.push(clear[i])
    }
    unsafe {
        mc.crypto_wipe(ptr[void](addr(clear[0])), u64(size))
    }
    return result
}
