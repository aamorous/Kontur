fun ownership_bit(bits: &list[u64], slot: int) -> bool =
(bits[slot / 64] & (u64(1) << u64(slot % 64))) != 0

fun ownership_set(bits: *list[u64], slot: int, value: bool) {
    mask := u64(1) << u64(slot % 64)
    if value {
        bits[slot / 64] |= mask
    } else {
        bits[slot / 64] &= ~mask
    }
}

