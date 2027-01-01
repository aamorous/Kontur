package connectionfile

import "std:crypto"
import "std:json"
import "envelope"
import native "./native.h"

@test fun signed_entries_and_envelope_share_the_same_monocypher() -> void or string {
    // RFC 8032 Ed25519 test vector 1. It is a public test seed.
    owner := Owner{format: "workspace-owner-1", master: crypto.hex(crypto.random(32)),
        seed: "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"}
    pubkey := public_key(&owner)?
    assert(pubkey == "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    seed := crypto.unhex(owner.seed)?
    sig := crypto.random(64)
    blank := "{HEADER}\n"
    unsafe {
        native.kc_document_sign(ptr[u8](sig), ptr[u8](seed), ptr[u8](blank), i32(blank.len))
    }
    initial := "{HEADER}{crypto.hex(&sig)}\n\n"
    signed := replace_entry(&owner, &initial, {name: "pad", data: "Проверка", connection: {"test.example"}})?
    body := verified_body(&signed, &pubkey)?
    hexkey := project_key(&owner, "pad")?
    entry := read_entry(&body, "pad", &hexkey)?
    assert(entry.data == "Проверка")
    // The prior format uses nonce || ciphertext || tag, just like envelope.
    packet := crypto.unbase64(body[33..body.len - 1])?
    key := crypto.unhex(&hexkey)?
    plain := envelope.open(&key, &packet) or return fail "incompatible record"
    assert(plain == json.encode(entry))
    return ok
}
