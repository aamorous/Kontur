package system

@test fun glyph_eviction_cannot_invalidate_the_current_frame() {
    tiles: list[GlyphTile]
    for i in 0..glyph_capacity {
        assert(replacement_tile(&tiles, 4) == i)
        tiles.push({used: 4})
    }
    assert(replacement_tile(&tiles, 4) == -1)
    tiles[7].used = 3
    tiles[11].used = 1
    assert(replacement_tile(&tiles, 4) == 11)
    tiles[11].used = 4
    assert(replacement_tile(&tiles, 4) == 7)
}
