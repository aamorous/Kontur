package envelope

import "std:crypto"

// Monocypher 4.0.3 tests/tis-ci-vectors.h, aead_ietf_vectors, second case.
@test fun opens_external_xchacha20_poly1305_packet() -> void or string {
    key := crypto.unhex("8019e8999c815c5723dbfbde05e6c71f118afc0dedb5b9f8dea398b2d764bca6")?
    // The upstream vector stores tag || ciphertext. The datagram stores
    // nonce || ciphertext || tag. Keep the published bytes verbatim.
    packet := crypto.unhex("8dfc023a9821939d389e38a072cf1b413bb1517c3fe83abe")?
    sealed := crypto.unhex("374190382975907a68e8a341faa0772aa0")?
    packet.push(sealed[TAG..])
    packet.push(sealed[..TAG])
    opened := open(&key, &packet) or return fail "external vector"
    assert(opened.len == 1 && opened[0] == 134)
    return ok
}

@test fun binary_packets_reject_damage_wrong_key_and_invalid_sizes() -> void or string {
    key := crypto.random(32)
    other := crypto.random(32)
    message: string
    for i in 0..MAX_BODY {
        message.push(u8(i % 256))
    }
    packet := seal(&key, &message) or return fail "seal"
    copy := open(&key, &packet) or return fail "open"
    assert(copy == message)
    assert(packet.len == MAX_BODY + OVERHEAD)
    assert(packet != (seal(&key, &message) or ""))
    assert((open(&other, &packet) or "") == "")
    for pos in &int[5] {
        0, NONCE - 1, NONCE, packet.len - TAG, packet.len - 1
    } {
        bad: string
        for i in 0..packet.len {
            bad.push(i == pos ? packet[i] ^ 1 : packet[i])
        }
        assert((open(&key, &bad) or "") == "")
    }
    message.push(0)
    assert((seal(&key, &message) or "") == "")
    assert((open(&key, "short") or "") == "")
    assert((seal("short", "body") or "") == "")
    return ok
}
