package meshreduce

import "std:binary"
import "std:zip"

struct Record {
    source, indices: list[u16]
}

pub struct Levels {
    vertices, triangles: int
    shapes: list[Record]
}

pub fun levels(vertices, triangles: int) -> Levels = {vertices: vertices, triangles: triangles}

pub fun append(l: *Levels, s: &Shape) -> void or string {
    if l.vertices > 65536 || l.vertices < 3 || s.source.len > l.vertices || s.indices.len < 3 || s.indices.len % 3 != 0 || s.indices.len / 3 > l.triangles {
        return fail "meshreduce: invalid geometry"
    }
    r: Record
    r.source.reserve(s.source.len)
    r.indices.reserve(s.indices.len)
    for id in &s.source {
        if int(id) >= l.vertices {
            return fail "meshreduce: invalid source index"
        }
        r.source.push(u16(id))
    }
    for id in &s.indices {
        if int(id) >= s.source.len {
            return fail "meshreduce: invalid vertex index"
        }
        r.indices.push(u16(id))
    }
    l.shapes.push(r.take())
    return ok
}

pub fun pack(l: &Levels) -> string = zip.zlib(binary.encode(l))

pub fun unpack(data: &string, vertices, triangles: int) -> Levels or string {
    raw := zip.unzlib(data, limit: 8388608)?
    l: Levels
    binary.decode(raw, *l, max_alloc: 8388608)?
    if l.vertices != vertices || l.triangles != triangles || l.shapes.len == 0 || l.shapes.len > 32 {
        return fail "meshreduce: different source geometry"
    }
    for s in &l.shapes {
        if s.source.len > vertices || s.indices.len < 3 || s.indices.len % 3 != 0 || s.indices.len / 3 > triangles {
            return fail "meshreduce: invalid size"
        }
        for id in &s.source {
            if int(id) >= vertices {
                return fail "meshreduce: invalid source index"
            }
        }
        for id in &s.indices {
            if int(id) >= s.source.len {
                return fail "meshreduce: invalid triangle index"
            }
        }
    }
    return ok l.take()
}

pub fun read(l: &Levels, index: int) -> Shape or string {
    if index < 0 || index >= l.shapes.len {
        return fail "meshreduce: missing level"
    }
    s: Shape
    s.source.reserve(l.shapes[index].source.len)
    s.indices.reserve(l.shapes[index].indices.len)
    for id in &l.shapes[index].source {
        s.source.push(u32(id))
    }
    for id in &l.shapes[index].indices {
        s.indices.push(u32(id))
    }
    return ok s.take()
}
