// Four-way A*. A caller-owned search replaces the old global scratch slots:
// independent searches can run on Kontur's parallel for without engine jobs.
package path

import "std:math"

pub struct Pos {
    pub x, y: int
}

// MaxCells fits both an index and the longest simple path in a signed
// 16-bit field. The two links belong to the frontier, parent to the route.
struct Node {
    stamp: u32
    cost, parent, prev, next: i16
}

pub struct Search {
    width, height: int
    nodes: list[Node]
    stamp: u32
    heads: i16[2]
}

pub const MaxCells: int = 128 * 128

pub fun open(width, height: int) -> Search or string {
    if width <= 0 || height <= 0 || width > MaxCells / height {
        return fail "path.open: сетка должна содержать от 1 до 16384 ячеек"
    }
    count := width * height
    out: Search = {width: width, height: height}
    out.nodes.reserve(count)
    for i in 0..count {
        out.nodes.push({})
    }
    return ok out
}

// Each unit step changes Manhattan distance by exactly one, so its A* key
// (cost + distance) either stays the same or grows by two. Only two keys
// can be live at once. Insert, move and pop need no heap or duplicates.
@inline fun push(s: *Search, bucket, cell: int, parent, cost: i16) {
    head := s.heads[bucket]
    if head >= 0 {
        s.nodes[head].prev = i16(cell)
    }
    s.nodes[cell] = {stamp: s.stamp, cost: cost, parent: parent, prev: -1, next: head}
    s.heads[bucket] = i16(cell)
}

@inline fun unlink(s: *Search, bucket, cell: int) {
    prev, next := s.nodes[cell].prev, s.nodes[cell].next
    if prev < 0 {
        s.heads[bucket] = next
    } else {
        s.nodes[prev].next = next
    }
    if next >= 0 {
        s.nodes[next].prev = prev
    }
}

fun build_route(s: &Search, goal: int, out: *list[Pos]) -> int {
    count := int(s.nodes[goal].cost)
    out.reserve(count)
    for i in 0..count {
        out.push({})
    }
    at := goal
    for reverse in 0..count {
        out[count - 1 - reverse] = {x: at % s.width, y: at / s.width}
        at = int(s.nodes[at].parent)
    }
    return count
}

// The start is excluded, the goal included. Zero means unreachable/invalid or
// start == goal, as in Odin. out is cleared; reserve its capacity before a frame.
// A blocked starting cell may be exited. walkable only reads its data.
pub fun find[T](s: *Search, start, target: &Pos, walkable: fun(&T, int, int) -> bool, data: &T, out: *list[Pos]) -> int {
    out.clear()
    width, height := s.width, s.height
    if width <= 0 || height <= 0 || start.x < 0 || start.y < 0 || start.x >= width || start.y >= height || target.x < 0 || target.y < 0 || target.x >= width || target.y >= height || start == target {
        return 0
    }
    if !walkable(data, target.x, target.y) {
        return 0
    }
    if s.stamp == 4294967295 {
        for node in *s.nodes {
            node.stamp = 0
        }
        s.stamp = 1
    } else {
        s.stamp += 1
    }
    s.heads = {-1, -1}
    active := 0
    goal := target.y * width + target.x
    push(*s, active, start.y * width + start.x, -1, 0)
    dx: int[4] = {1, -1, 0, 0}
    dy: int[4] = {0, 0, 1, -1}
    for {
        if s.heads[active] < 0 {
            active = 1 - active
            if s.heads[active] < 0 {
                return 0
            }
        }
        cell := int(s.heads[active])
        if cell == goal {
            return build_route(s, goal, *out)
        }
        unlink(*s, active, cell)
        cost := s.nodes[cell].cost + 1
        x, y := cell % width, cell / width
        distance := math.abs(x - target.x) + math.abs(y - target.y)
        for d in 0..4 {
            nx, ny := x + dx[d], y + dy[d]
            if nx < 0 || ny < 0 || nx >= width || ny >= height {
                continue
            }
            next := ny * width + nx
            if s.nodes[next].stamp == s.stamp {
                if s.nodes[next].cost <= cost {
                    continue
                }
                // A shorter path can only move a pending node from the
                // later bucket into the active one. Settled costs are final.
                unlink(*s, 1 - active, next)
            } else if next != goal && !walkable(data, nx, ny) {
                // The callback is read-only. Remember walls for this query.
                s.nodes[next].stamp = s.stamp
                s.nodes[next].cost = -1
                continue
            }
            closer := math.abs(nx - target.x) + math.abs(ny - target.y) < distance
            push(*s, closer ? active : 1 - active, next, i16(cell), cost)
        }
    }
}
