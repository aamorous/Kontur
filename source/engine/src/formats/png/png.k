// Lossless RGBA8 output for asset preparation, top row first.
package png

import "std:zip"

file fun put32(out: *string, n: int) {
    for shift in 0..4 {
        out.push(u8((n >> u32((3 - shift) * 8)) & 255))
    }
}

file fun chunk(out: *string, tag, data: &string) {
    put32(*out, data.len)
    start := out.len
    out.push(tag)
    out.push(data)
    crc := zip.crc32(out[start..])
    put32(*out, crc)
}

// The Sub filter stores a component's delta from the same component of
// its left neighbour. It helps painted flat areas compress, and avoids
// changing the default output of existing tools.
pub fun rgba(width, height: int, pixels: &list[u8], sub: bool = false) -> string or string {
    if width < 1 || height < 1 || width > 16384 || height > 16384 || pixels.len != width * height * 4 {
        return fail "png.rgba: invalid dimensions or RGBA8 data"
    }
    header: string
    put32(*header, width)
    put32(*header, height)
    header.push("\x08\x06\x00\x00\x00")
    rows: string
    rows.reserve(height * (width * 4 + 1))
    for y in 0..height {
        rows.push(u8(sub ? 1 : 0))
        start := y * width * 4
        for at in start..start + width * 4 {
            if sub && at >= start + 4 {
                rows.push(u8((int(pixels[at]) - int(pixels[at - 4]) + 256) & 255))
            } else {
                rows.push(pixels[at])
            }
        }
    }
    out := "\x89PNG\r\n\x1a\n".clone()
    chunk(*out, "IHDR", &header)
    chunk(*out, "IDAT", zip.zlib(&rows))
    chunk(*out, "IEND", "")
    return ok out
}
