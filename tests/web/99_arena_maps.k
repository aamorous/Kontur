struct Request {
    memory: arena
    tags: map[string, list[int]] in memory
}

fun count(tags: *map[string, list[int]]) {
    tags["first"].push(1)
    tags["second"].push(2)
}

fun overwrite(counts: *map[int, int]) {
    other: map[int, int]
    other[7] = 8
    counts = other
}

fun main() {
    frame: arena
    hits: map[int, int] in frame
    for i in 0..1000 {
        hits[i] += 2
    }
    assert(frame.used() > 0 && hits.len == 1000)
    for i in 0..500 {
        assert((hits.remove(i) or -1) == 2)
    }
    saved := hits.take()
    frame.reset()
    assert(hits.len == 0 && saved.len == 500 && saved[999] == 2)
    hits[1] = 10
    assert(frame.used() > 0 && hits[1] == 10)
    replacement: map[int, int]
    replacement[11] = 12
    prev := hits.take(replacement)
    assert(prev[1] == 10 && hits[11] == 12)
    overwrite(*hits)
    assert(hits[7] == 8)
    frame.reset()
    assert(hits.len == 0 && prev[1] == 10)
    q: Request
    count(*q.tags)
    duplicate := q.clone()
    q.memory.reset()
    assert(q.tags.len == 0 && duplicate.tags["second"][0] == 2)
    q.tags["new"].push(3)
    assert(q.memory.used() > 0 && q.tags["new"][0] == 3)
}
