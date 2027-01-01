package texmip

@test fun exact_chain_size_odd_and_thin() -> void or string {
    assert(byte_count(0, 1) == 0 && byte_count(1, 20000) == 0)
    assert(byte_count(4096, 4096) == 89478484)
    assert(byte_count(4096, 4096, false) == 67108864)
    assert(byte_count(3, 5) == (15 + 2 + 1) * 4)
    assert(byte_count(1, 8) == 60)
    for w in 1..24 {
        for h in 1..24 {
            p: list[u8]
            for i in 0..w * h {
                p.push(123)
                p.push(12)
                p.push(137)
                p.push(245)
            }
            append_chain(*p, w, h)?
            assert(p.len == byte_count(w, h))
            for i in w * h..p.len / 4 {
                assert(p[i * 4] == 123 && p[i * 4 + 1] == 12 && p[i * 4 + 2] == 137 && p[i * 4 + 3] == 245)
            }
        }
    }
    return ok
}

@test fun even_filter_matches_reference_with_mixed_alpha() -> void or string {
    p: list[u8]
    for i in 0..64 * 32 {
        p.push(u8(i & 255))
        p.push(u8((i * 123) & 255))
        p.push(u8((i / 7) & 255))
        p.push(i < 512 ? u8(255) : i < 1024 ? u8(0) : i < 1536 ? u8(17) : u8((i * 13) & 255))
    }
    append_level(*p, 64, 32)?
    at := 64 * 32 * 4
    for y in 0..16 {
        for x in 0..32 {
            pixel := filtered_box(&p, 0, 64, 2 * x, 2 * y, 2 * x + 2, 2 * y + 2)
            for c in 0..4 {
                assert(p[at + c] == pixel[c])
            }
            at += 4
        }
    }
    return ok
}

@test fun transparent_edges_use_alpha_and_include_last_pixel() -> void or string {
    p: list[u8] = {255, 0, 0, 0, 255, 0, 0, 0, 0, 120, 230, 255}
    append_chain(*p, 3, 1)?
    assert(p.len == 16 && p[12] == 0 && p[13] == 120 && p[14] == 230 && p[15] == 85)
    return ok
}
