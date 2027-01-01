package palette

import "std:sort"

// A page has at most 4096² pixels. In a nonempty histogram bin, count-1
// therefore fits in 24 bits. The high byte is a temporary channel sort key,
// followed by the original RGBA word for deterministic ties.
file fun rgba(bin: u64) -> u32 = u32((bin >> 24) & 0xffffffff)

file fun weight(bin: u64) -> int = int(bin & 0xffffff) + 1

file fun channel(color: u32, axis: int) -> int = int((color >> u32(axis * 8)) & 255)

file fun pixel(data: &list[u8], i: int) -> u32 {
    return u32(data[i]) | (u32(data[i + 1]) << 8) | (u32(data[i + 2]) << 16) | (u32(data[i + 3]) << 24)
}

struct Region {
    start, end, total, score, axis: int
}

file fun importance(axis: int) -> int {
    weights: int[4] = {2, 3, 1, 4}
    return weights[axis]
}

file fun region(bins: &list[u64], start, end: int) -> Region {
    low: int[4] = {255, 255, 255, 255}
    high: int[4]
    r: Region = {start: start, end: end}
    for i in start..end {
        r.total += weight(bins[i])
        for c in 0..4 {
            x := channel(rgba(bins[i]), c)
            if x < low[c] {
                low[c] = x
            }
            if x > high[c] {
                high[c] = x
            }
        }
    }
    for c in 0..4 {
        score := (high[c] - low[c]) * importance(c) * r.total
        if score > r.score {
            r.score = score
            r.axis = c
        }
    }
    return r
}

file fun split(bins: *list[u64], parts: *list[Region], limit: int) {
    scratch: list[u64]
    for parts.len < limit {
        pick := 0
        for i in 1..parts.len {
            if parts[i].score > parts[pick].score {
                pick = i
            }
        }
        r := parts[pick]
        if r.score == 0 {
            break
        }
        scratch.clear()
        scratch.reserve(r.end - r.start)
        for i in r.start..r.end {
            key := u64(channel(rgba(bins[i]), r.axis)) << 56
            scratch.push(key | (bins[i] & 0x00ffffffffffffff))
        }
        sort.asc(*scratch)
        sum := 0
        mid := r.start
        for j, bin in &scratch {
            bins[r.start + j] = bin
            if sum < r.total / 2 && j + 1 < scratch.len {
                sum += weight(bin)
                mid += 1
            }
        }
        parts[pick] = region(bins, r.start, mid)
        parts.push(region(bins, mid, r.end))
    }
}

file fun average(bins: &list[u64], r: Region) -> u32 {
    sums: int[4]
    for i in r.start..r.end {
        for c in 0..4 {
            sums[c] += channel(rgba(bins[i]), c) * weight(bins[i])
        }
    }
    color: u32
    for c in 0..4 {
        color |= u32((sums[c] + r.total / 2) / r.total) << u32(c * 8)
    }
    return color
}

file fun nearest(source: u32, colors: &list[u32], opaque, semi: bool) -> u32 {
    solid := channel(source, 3) == 255
    best := 1000000
    mapped := colors[0]
    for color in &colors {
        if (solid ? opaque : semi) && (channel(color, 3) == 255) != solid {
            continue
        }
        distance := 0
        for c in 0..4 {
            d := channel(source, c) - channel(color, c)
            distance += d * d * importance(c)
        }
        if distance < best {
            best = distance
            mapped = color
        }
    }
    return mapped
}

pub fun quantize(data: *list[u8], limit: int) -> void or string {
    if limit == 0 {
        return ok
    }
    if limit < 2 || limit > 256 {
        return fail "atlas colors must be 0 or 2..256"
    }
    if data.len % 4 != 0 || data.len > 4096 * 4096 * 4 {
        return fail "invalid atlas page"
    }
    budget := limit
    bins: list[u64]
    {
        words: list[u32]
        words.reserve(data.len / 4)
        for i in 0..(data.len / 4) {
            j := 4 * i
            if data[j + 3] == 0 {
                budget = limit - 1
                for c in 0..3 {
                    data[j + c] = 0
                }
            } else {
                words.push(pixel(data, j))
            }
        }
        sort.asc(*words)
        for word in &words {
            if bins.len != 0 && rgba(bins[bins.len - 1]) == word {
                bins[bins.len - 1] += 1
            } else {
                bins.push(u64(word) << 24)
            }
        }
    }
    if bins.len <= budget {
        return ok
    }
    first := 0
    for first < bins.len && channel(rgba(bins[first]), 3) < 255 {
        first += 1
    }
    parts: list[Region]
    if first > 0 && first < bins.len && budget >= 2 {
        parts.push(region(&bins, 0, first))
        parts.push(region(&bins, first, bins.len))
    } else {
        parts.push(region(&bins, 0, bins.len))
    }
    split(*bins, *parts, budget)
    colors: list[u32]
    opaque, semi: bool
    for part in &parts {
        color := average(&bins, part)
        if parts.len == 1 && first < bins.len {
            color |= 0xff000000
        }
        if channel(color, 3) == 255 {
            opaque = true
        } else {
            semi = true
        }
        colors.push(color)
    }
    // Replace the histogram with sorted source -> destination pairs.
    for bin in *bins {
        source := rgba(bin)
        bin = (u64(source) << 32) | u64(nearest(source, &colors, opaque, semi))
    }
    sort.asc(*bins)
    for i in 0..(data.len / 4) {
        j := i * 4
        if data[j + 3] == 0 {
            continue
        }
        key := u64(pixel(data, j)) << 32
        lo := 0
        hi := bins.len
        for lo < hi {
            mid := (lo + hi) / 2
            if bins[mid] < key {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        for c in 0..4 {
            data[j + c] = u8((bins[lo] >> u64(c * 8)) & 255)
        }
    }
    return ok
}

// Repeat the edge texels in the padding so filtering cannot sample a neighbour.
pub fun blit(page: *list[u8], width, height: int, src: &list[u8], w, h, x, y, pad: int) -> void or string {
    if width < 1 || height < 1 || width > 4096 || height > 4096 || page.len != width * height * 4 ||
    w < 1 || h < 1 || w > width || h > height || src.len != w * h * 4 ||
    pad < 0 || x < pad || y < pad || x > width || y > height ||
    w > width - x - pad || h > height - y - pad {
        return fail "atlas rectangle is outside the page"
    }
    for dy in 0..(h + 2 * pad) {
        sy := dy < pad ? 0 : dy >= h + pad ? h - 1 : dy - pad
        for dx in 0..(w + 2 * pad) {
            sx := dx < pad ? 0 : dx >= w + pad ? w - 1 : dx - pad
            at := ((y + dy - pad) * width + x + dx - pad) * 4
            from_pixel := (sy * w + sx) * 4
            for c in 0..4 {
                page[at + c] = src[from_pixel + c]
            }
        }
    }
    return ok
}
