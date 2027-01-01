package png

import "std:zip"

@test fun sub_filter_is_bytewise_and_resets_each_row() {
    pixels: list[u8] = {249, 16, 31, 255, 3, 12, 31, 0, 2, 4, 6, 0, 254, 4, 7, 255}
    for sub in &bool[2] {
        false, true
    } {
        data := rgba(2, 2, &pixels, sub) or ""
        assert(data.len > 57 && data[37..41] == "IDAT")
        rows := zip.unzlib(data[41..data.len - 16], limit: 18) or ""
        assert(rows.len == 18)
        for row in 0..2 {
            assert(rows[row * 9] == (sub ? 1 : 0))
            for j in 0..8 {
                base := row * 8 + j
                left := sub && j >= 4 ? int(pixels[base - 4]) : 0
                assert((int(rows[row * 9 + 1 + j]) + left) % 256 == int(pixels[base]))
            }
        }
    }
}

@test fun reject_incomplete_scanlines() {
    assert((rgba(1, 1, {1, 2, 3}) or "") == "")
    assert((rgba(0, 1, {}, sub: true) or "") == "")
}
