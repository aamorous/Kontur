// Nonzero-winding paths retain the original font contours and their counters.
package shape

import "std:math"
import "engine:internal/render"

pub enum PathVerb {
    Move
    Line
    Quadratic
    Cubic
}

pub struct PathCommand {
    pub verb: PathVerb
    pub to, control, control2: vec2
}

struct PathEdge {
    a, b: vec2
}

struct PathYRange {
    lo, hi: int
}

struct PathYBin {
    start, count, cursor: int
}

struct PathEndpoint {
    x: f32
    index: int
}

struct PathCut {
    mid, lo, hi: f32
    winding: int
}

fun path_cross(a, b: &vec2) -> f32 {
    return a.x * b.y - a.y * b.x
}

fun path_edge(c: *Canvas, a, b: &vec2) {
    if a != b {
        c.path_edges.push({a, b})
    }
}

fun path_distance(q, a, b: &vec2) -> f32 {
    d := b - a
    length := math.dot(d, d)
    t := length > 0 ? math.clamp(math.dot(q - a, d) / length, f32(0), f32(1)) : f32(0)
    return math.length(q - a - d * t)
}

fun path_linear(c: &Canvas, p: &vec2) -> vec2 {
    return c.state.transform.x * p.x + c.state.transform.y * p.y
}

fun path_quadratic(c: *Canvas, a, control, b: &vec2, error: f32, depth: int) {
    if depth >= 16 || path_distance(path_linear(c, control - a), {}, path_linear(c, b - a)) <= error {
        path_edge(*c, a, b)
        return
    }
    left, right := (a + control) / 2, (control + b) / 2
    middle := (left + right) / 2
    path_quadratic(*c, a, left, middle, error, depth + 1)
    path_quadratic(*c, middle, right, b, error, depth + 1)
}

fun path_cubic(c: *Canvas, a, p, q, b: &vec2, error: f32, depth: int) {
    if depth >= 16 || math.max(path_distance(path_linear(c, p - a), {}, path_linear(c, b - a)), path_distance(path_linear(c, q - a), {}, path_linear(c, b - a))) <= error {
        path_edge(*c, a, b)
        return
    }
    ap, pq, qb := (a + p) / 2, (p + q) / 2, (q + b) / 2
    left, right := (ap + pq) / 2, (pq + qb) / 2
    middle := (left + right) / 2
    path_cubic(*c, a, ap, left, middle, error, depth + 1)
    path_cubic(*c, middle, right, qb, b, error, depth + 1)
}

fun path_sort(values: *list[f32]) {
    for i in 1..values.len {
        value := values[i]
        j := i
        for j > 0 && values[j - 1] > value {
            values[j] = values[j - 1]
            j -= 1
        }
        values[j] = value
    }
}

fun path_intersection(a, b, p, q: &vec2) -> f32? {
    rx, ry := f64(b.x) - f64(a.x), f64(b.y) - f64(a.y)
    sx, sy := f64(q.x) - f64(p.x), f64(q.y) - f64(p.y)
    denominator := rx * sy - ry * sx
    if math.abs(denominator) < 1e-18 {
        return none
    }
    dx, dy := f64(p.x) - f64(a.x), f64(p.y) - f64(a.y)
    numerator := dx * sy - dy * sx
    if denominator > 0 && (numerator <= 0 || numerator >= denominator) {
        return none
    }
    if denominator < 0 && (numerator >= 0 || numerator <= denominator) {
        return none
    }
    t := numerator / denominator
    if !(t > 0 && t < 1) {
        return none
    }
    u := (dx * ry - dy * rx) / denominator
    if u >= -1e-12 && u <= 1 + 1e-12 {
        return f32(t)
    }
    return none
}

fun path_x(edge: &PathEdge, y: f32) -> f32 {
    return edge.a.x + (y - edge.a.y) / (edge.b.y - edge.a.y) * (edge.b.x - edge.a.x)
}

// Conservative monotone Y buckets retain original edge order and exact f64 tests.
// Each edge occupies all bins touched by its closed [minY,maxY] interval.
fun path_y_bucket(c: &Canvas, y: f64) -> int {
    return int(math.clamp((y - c.path_y_min) * c.path_y_scale, f64(0), f64(c.path_y_bins.len - 1)))
}

fun path_prepare_inside(c: *Canvas) {
    c.path_y_ranges.clear()
    c.path_y_bins.clear()
    c.path_y_indices.clear()
    if c.path_edges.len == 0 {
        return
    }
    low, high := f64(c.path_edges[0].a.y), f64(c.path_edges[0].a.y)
    for edge in &c.path_edges {
        low = math.min(low, math.min(f64(edge.a.y), f64(edge.b.y)))
        high = math.max(high, math.max(f64(edge.a.y), f64(edge.b.y)))
    }
    count := math.clamp(c.path_edges.len / 8, 1, 64)
    c.path_y_min = low
    c.path_y_scale = high > low ? f64(count) / (high - low) : f64(0)
    // Limit index slots to at most 4E, including the all-vertical worst case.
    for {
        c.path_y_ranges.clear()
        c.path_y_bins.clear()
        for i in 0..count {
            c.path_y_bins.push({})
        }
        for edge in &c.path_edges {
            lo := path_y_bucket(c, math.min(f64(edge.a.y), f64(edge.b.y)))
            hi := path_y_bucket(c, math.max(f64(edge.a.y), f64(edge.b.y)))
            c.path_y_ranges.push({lo, hi})
            for bin in lo..=hi {
                c.path_y_bins[bin].count += 1
            }
        }
        total := 0
        for bin in *c.path_y_bins {
            bin.start = total
            bin.cursor = total
            total += bin.count
        }
        if total <= c.path_edges.len * 4 || count == 1 {
            c.path_y_indices.reserve(c.path_edges.len * 4)
            for i in 0..total {
                c.path_y_indices.push(0)
            }
            break
        }
        count = math.max(1, count / 2)
        c.path_y_scale = high > low ? f64(count) / (high - low) : f64(0)
    }
    for i, range in &c.path_y_ranges {
        for index in range.lo..=range.hi {
            at := c.path_y_bins[index].cursor
            c.path_y_indices[at] = i
            c.path_y_bins[index].cursor += 1
        }
    }
}

fun path_inside(c: &Canvas, x, y: f64) -> bool {
    winding := 0
    if c.path_y_bins.len == 0 {
        return false
    }
    bin := c.path_y_bins[path_y_bucket(c, y)]
    for at in bin.start..bin.start + bin.count {
        edge := c.path_edges[c.path_y_indices[at]]
        if (f64(edge.a.y) <= y) == (f64(edge.b.y) <= y) {
            continue
        }
        // Classification offsets can be smaller than one pixel by thousands
        // of times. A float x-intercept loses that offset far from the origin
        // and drops short boundary edges, opening an entire scan band.
        side := (f64(edge.b.x) - f64(edge.a.x)) * (y - f64(edge.a.y)) - (f64(edge.b.y) - f64(edge.a.y)) * (x - f64(edge.a.x))
        if (side > 0) == (edge.b.y > edge.a.y) {
            winding += edge.b.y > edge.a.y ? 1 : -1
        }
    }
    return winding != 0
}

// Derive the actual nonzero boundary after splitting contour intersections.
// Internal stroke edges must not acquire an AA seam or be expanded twice.
fun path_boundaries(c: *Canvas) {
    c.path_boundary.clear()
    path_prepare_inside(*c)
    for i, edge in &c.path_edges {
        c.path_splits.clear()
        c.path_splits.push(0)
        c.path_splits.push(1)
        for j, other in &c.path_edges {
            if i == j {
                continue
            }
            if t := path_intersection(edge.a, edge.b, other.a, other.b) {
                c.path_splits.push(t)
            }
        }
        path_sort(*c.path_splits)
        for k in 0..c.path_splits.len - 1 {
            ta, tb := c.path_splits[k], c.path_splits[k + 1]
            a := ta == 0 ? edge.a : ta == 1 ? edge.b : edge.a + (edge.b - edge.a) * ta
            b := tb == 0 ? edge.a : tb == 1 ? edge.b : edge.a + (edge.b - edge.a) * tb
            d := b - a
            length := math.length(d)
            if length <= 1e-6 {
                continue
            }
            normal := vec2{-d.y, d.x} / length
            // Sample on the original segment in double precision. Rounded
            // split endpoints need not lie exactly on that segment; a finite
            // offset can also cross a neighbouring, very close bold contour.
            middle := (f64(c.path_splits[k]) + f64(c.path_splits[k + 1])) / 2
            x := f64(edge.a.x) + (f64(edge.b.x) - f64(edge.a.x)) * middle
            y := f64(edge.a.y) + (f64(edge.b.y) - f64(edge.a.y)) * middle
            epsilon := math.min(f64(0.000001), f64(length) * 0.000001)
            dx, dy := f64(normal.x) * epsilon, f64(normal.y) * epsilon
            left, right := path_inside(c, x + dx, y + dy), path_inside(c, x - dx, y - dy)
            if left != right {
                c.path_boundary.push(left ? PathEdge{a, b} : PathEdge{b, a})
            }
        }
    }
    path_endpoint_index(*c, false)
    // Independently split intersections can differ by one f32 ULP. The
    // neighbour relation already identifies the same topological vertex;
    // retain one exact endpoint before offsetting, so no open contour results.
    for i in 0..c.path_boundary.len {
        next := path_neighbor(c, i, false)
        if next >= 0 {
            endpoint := c.path_boundary[next].a
            c.path_boundary[i].b = endpoint
        }
    }
    path_endpoint_index(*c, true)
}

fun path_normal(edge: &PathEdge) -> vec2 {
    d := edge.b - edge.a
    return vec2{d.y, -d.x} / math.length(d)
}

fun path_neighbor_in(c: &Canvas, index: int, before: bool, values: &list[PathEndpoint]) -> int {
    edge := c.path_boundary[index]
    direction := edge.b - edge.a
    endpoint := before ? edge.a : edge.b
    // Preserve original enumeration, including alignment NaNs after a short
    // boundary collapses during endpoint repair. Small candidate sets fit on
    // the stack; dense endpoint clusters retain the original linear matcher.
    low, high := f64(endpoint.x) - 0.00100001, f64(endpoint.x) + 0.00100001
    lo, hi := 0, values.len
    for lo < hi {
        middle := lo + (hi - lo) / 2
        if f64(values[middle].x) < low {
            lo = middle + 1
        } else {
            hi = middle
        }
    }
    candidates: int[16]
    count := 0
    for at in lo..values.len {
        if f64(values[at].x) > high {
            break
        }
        if values[at].index == index {
            continue
        }
        if count == candidates.len {
            return path_neighbor_linear(c, index, before)
        }
        candidates[count] = values[at].index
        count += 1
    }
    for i in 1..count {
        value := candidates[i]
        at := i
        for at > 0 && candidates[at - 1] > value {
            candidates[at] = candidates[at - 1]
            at -= 1
        }
        candidates[at] = value
    }
    best := -1
    score: f32 = -2
    nearest: f32 = 0.001
    for at in 0..count {
        i := candidates[at]
        other := c.path_boundary[i]
        match := before ? other.b : other.a
        distance := math.length(match - endpoint)
        if distance > nearest {
            continue
        }
        d := other.b - other.a
        alignment := math.dot(direction, d) / (math.length(direction) * math.length(d))
        if best < 0 || distance < nearest || alignment > score {
            nearest = distance
            score = alignment
            best = i
        }
    }
    return best
}

fun path_join(a, b: &vec2) -> vec2 {
    denominator := 1 + math.dot(a, b)
    if denominator <= 0.00001 {
        return b
    }
    return (a + b) / denominator
}

// AA core and fringe must share the exact join polygon. Using a rounded
// inset with a bounded miter fringe leaves pinholes at sharp concave corners.
fun path_aa_join(a, b: &vec2) -> vec2 {
    join := path_join(a, b)
    length := math.length(join)
    return length > 4 ? join * (4 / length) : join
}

// Ink offsets happen locally before affine transforms; synthetic bold keeps
// the same signed-distance expansion even under anisotropic Canvas scale.
fun path_offset(c: *Canvas, distance: f32, screen: bool) {
    c.path_edges.clear()
    for i, edge in &c.path_boundary {
        n := path_normal(edge)
        a, b := edge.a + n * distance, edge.b + n * distance
        previous, next := path_neighbor(c, i, true), path_neighbor(c, i, false)
        if previous >= 0 {
            other := c.path_boundary[previous]
            turn := path_cross(other.b - other.a, edge.b - edge.a)
            if screen || turn * distance <= 0 {
                a = edge.a + (screen ? path_aa_join(path_normal(other), n) : path_join(path_normal(other), n)) * distance
            }
        }
        turning: f32 = 0
        end_normal := n
        if next >= 0 {
            other := c.path_boundary[next]
            end_normal = path_normal(other)
            turning = path_cross(edge.b - edge.a, other.b - other.a)
            if screen || turning * distance <= 0 {
                b = edge.b + (screen ? path_aa_join(n, end_normal) : path_join(n, end_normal)) * distance
            }
        }
        path_edge(*c, a, b)
        if !screen && next >= 0 && turning * distance > 0 {
            angle := math.atan2(path_cross(n, end_normal), math.dot(n, end_normal))
            radius := math.abs(distance)
            steps := screen ? arc_count(radius * pixel_scale(c), angle, 0.125) : curve_steps(c, radius, angle * f32(180 / math.PI))
            previous_point := edge.b + n * distance
            for step in 1..=steps {
                t := angle * f32(step) / f32(steps)
                rotated := vec2{n.x * math.cos(t) - n.y * math.sin(t), n.x * math.sin(t) + n.y * math.cos(t)}
                p := step == steps ? edge.b + end_normal * distance : edge.b + rotated * distance
                path_edge(*c, previous_point, p)
                previous_point = p
            }
        }
    }
}

// A positive dilation is the union of the original ink, outward edge
// rectangles and convex circular sectors. Cancelling their shared inner edges
// leaves this convolution path. Concave corners retain the original vertex:
// replacing it with a miter can change winding when a counter shrinks away.
fun path_dilate(c: *Canvas, distance: f32) {
    c.path_edges.clear()
    for i, edge in &c.path_boundary {
        n := path_normal(edge)
        path_edge(*c, edge.a + n * distance, edge.b + n * distance)
        next := path_neighbor(c, i, false)
        if next < 0 {
            continue
        }
        other := c.path_boundary[next]
        end_normal := path_normal(other)
        turn := path_cross(edge.b - edge.a, other.b - other.a)
        if turn > 0 {
            angle := math.atan2(path_cross(n, end_normal), math.dot(n, end_normal))
            steps := curve_steps(c, distance, angle * f32(180 / math.PI))
            previous := edge.b + n * distance
            for step in 1..=steps {
                t := angle * f32(step) / f32(steps)
                rotated := vec2{n.x * math.cos(t) - n.y * math.sin(t), n.x * math.sin(t) + n.y * math.cos(t)}
                p := step == steps ? edge.b + end_normal * distance : edge.b + rotated * distance
                path_edge(*c, previous, p)
                previous = p
            }
        }
        else if n != end_normal {
            vertex := edge.b.clone()
            path_edge(*c, vertex + n * distance, vertex)
            path_edge(*c, vertex, vertex + end_normal * distance)
        }
    }
}

// A concave arc smaller than half a pixel must stop at its medial point.
// Continuing its outer offset through that point reverses the fringe edges,
// making several translucent triangles cover the same pixel.
fun path_outer_extent(edge: &PathEdge, a, b: &vec2, half_pixel: f32) -> f32 {
    direction := edge.b - edge.a
    length := math.length(direction)
    if !(length > 0) {
        return half_pixel
    }
    contraction := math.dot(a - b, direction) / length
    return contraction > 0 ? math.min(half_pixel, length / contraction) : half_pixel
}

fun path_fringe(c: *Canvas, rgba: u32) {
    half_pixel := 0.5 / pixel_scale(c)
    transparent := rgba & 0x00ffffff
    for i, edge in &c.path_boundary {
        normal := path_normal(edge)
        a, b := normal, normal
        previous, next := path_neighbor(c, i, true), path_neighbor(c, i, false)
        if previous >= 0 {
            a = path_aa_join(path_normal(c.path_boundary[previous]), normal)
        }
        if next >= 0 {
            b = path_aa_join(normal, path_normal(c.path_boundary[next]))
        }
        extent := path_outer_extent(edge, a, b, half_pixel)
        outer_a, outer_b := extent, extent
        if previous >= 0 {
            prior := c.path_boundary[previous]
            join := path_normal(prior)
            before := path_neighbor(c, previous, true)
            if before >= 0 {
                join = path_aa_join(path_normal(c.path_boundary[before]), join)
            }
            outer_a = math.min(outer_a, path_outer_extent(prior, join, a, half_pixel))
        }
        if next >= 0 {
            following := c.path_boundary[next]
            join := path_normal(following)
            after := path_neighbor(c, next, false)
            if after >= 0 {
                join = path_aa_join(join, path_normal(c.path_boundary[after]))
            }
            outer_b = math.min(outer_b, path_outer_extent(following, b, join, half_pixel))
        }
        inside_a, inside_b := edge.a - a * half_pixel, edge.b - b * half_pixel
        outside_a, outside_b := edge.a + a * outer_a, edge.b + b * outer_b
        alpha_a := u32(f32(rgba >> 24) * (half_pixel - outer_a) / (2 * half_pixel))
        alpha_b := u32(f32(rgba >> 24) * (half_pixel - outer_b) / (2 * half_pixel))
        quad(*c, {pos: inside_a, rgba: rgba}, {pos: outside_a, rgba: transparent | (alpha_a << 24)}, {pos: outside_b, rgba: transparent | (alpha_b << 24)}, {pos: inside_b, rgba: rgba}, {})
    }
}

fun path_triangle(c: *Canvas, a, b, d: &vec2, rgba: u32) {
    lo := vec2{math.min(a.x, math.min(b.x, d.x)), math.min(a.y, math.min(b.y, d.y))}
    hi := vec2{math.max(a.x, math.max(b.x, d.x)), math.max(a.y, math.max(b.y, d.y))}
    if !visible(c, lo, hi) {
        return
    }
    base := batch(*c, {}, 3, 3)
    c.vertices.push({pos: a, rgba: rgba})
    c.vertices.push({pos: b, rgba: rgba})
    c.vertices.push({pos: d, rgba: rgba})
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
}

// Split at every vertex and proper crossing. A winding sweep fills the union
// of overlapping strokes while opposite-oriented counters remain empty.
fun path_fill_edges(c: *Canvas, rgba: u32, bounded_work: bool = false) -> bool {
    path_prepare_inside(*c)
    c.path_levels.clear()
    for i, edge in &c.path_edges {
        c.path_levels.push(edge.a.y)
        c.path_levels.push(edge.b.y)
        for j in i + 1..c.path_edges.len {
            other := c.path_edges[j]
            if t := path_intersection(edge.a, edge.b, other.a, other.b) {
                c.path_levels.push(edge.a.y + (edge.b.y - edge.a.y) * t)
                if bounded_work && c.path_levels.len > 8192 {
                    return false
                }
            }
        }
    }
    path_sort(*c.path_levels)
    for row in 0..c.path_levels.len - 1 {
        y0, y1 := c.path_levels[row], c.path_levels[row + 1]
        if y1 - y0 <= 1e-6 {
            continue
        }
        if c.bounded && (y1 <= c.bounds.y || y0 >= c.bounds.y + c.bounds.h) {
            continue
        }
        if c.state.clipped && (c.state.clip.w <= 0 || c.state.clip.h <= 0 || y1 <= c.state.clip.y || y0 >= c.state.clip.y + c.state.clip.h) {
            continue
        }
        middle := (y0 + y1) / 2
        c.path_cuts.clear()
        bin := c.path_y_bins[path_y_bucket(c, f64(middle))]
        for at in bin.start..bin.start + bin.count {
            edge := c.path_edges[c.path_y_indices[at]]
            if (edge.a.y <= middle) == (edge.b.y <= middle) {
                continue
            }
            cut := PathCut{path_x(edge, middle), path_x(edge, y0), path_x(edge, y1), edge.b.y > edge.a.y ? 1 : -1}
            c.path_cuts.push(cut)
            at := c.path_cuts.len - 1
            for at > 0 && c.path_cuts[at - 1].mid > cut.mid {
                c.path_cuts[at] = c.path_cuts[at - 1]
                at -= 1
            }
            c.path_cuts[at] = cut
        }
        winding := 0
        left: PathCut
        for cut in &c.path_cuts {
            before := winding
            winding += cut.winding
            if before == 0 && winding != 0 {
                left = cut
            }
            if before != 0 && winding == 0 {
                a, b, d, e := vec2{left.lo, y0}, vec2{cut.lo, y0}, vec2{cut.hi, y1}, vec2{left.hi, y1}
                path_triangle(*c, a, b, d, rgba)
                path_triangle(*c, a, d, e, rgba)
                if bounded_work && c.vertices.len > 24000 {
                    return false
                }
            }
        }
    }
    return true
}

fun path_commands(c: *Canvas, commands: &list[PathCommand], scale, error: f32) -> vec2 {
    c.path_edges.clear()
    first, previous: vec2
    have := false
    origin := commands[0].to
    for command in &commands {
        to := (command.to - origin) * scale
        switch command.verb {
        case Move:
            if have {
                path_edge(*c, previous, first)
            }
            first = to
            previous = to
            have = true
        case Line:
            if have {
                path_edge(*c, previous, to)
                previous = to
            }
        case Quadratic:
            if have {
                path_quadratic(*c, previous, (command.control - origin) * scale, to, error, 0)
                previous = to
            }
        case Cubic:
            if have {
                path_cubic(*c, previous, (command.control - origin) * scale, (command.control2 - origin) * scale, to, error, 0)
                previous = to
            }
        }
    }
    if have {
        path_edge(*c, previous, first)
    }
    return origin
}

// Solid geometry for vector documents. A shared path sweep preserves glyph
// counters and overlaps as well as the screen painter does.
pub fun solid_path(c: *Canvas, commands: &list[PathCommand], scale: f32) -> bool {
    if commands.len == 0 {
        return true
    }
    at := path_commands(*c, commands, scale, 0.125) * scale
    if c.path_edges.len > 1024 {
        return false
    }
    for edge in *c.path_edges {
        edge = {edge.a + at, edge.b + at}
    }
    return path_fill_edges(*c, 0xffffffff, bounded_work: true)
}

// Outlines are borrowed immutable font data. Scratch buffers belong to Canvas'
// frame arena and reuse their warm capacity; no global cache or malloc in draw.
pub fun fill_path_rgba8(c: *Canvas, commands: &list[PathCommand], rgba: u32, offset: &vec2 = {}, scale: f32 = 1, expand: f32 = 0) {
    if commands.len == 0 || !(scale > 0) {
        return
    }
    origin := path_commands(*c, commands, scale, 0.125 / pixel_scale(c))
    if expand != 0 {
        path_boundaries(*c)
        if expand > 0 {
            path_dilate(*c, expand * scale)
        }
        else {
            path_offset(*c, expand * scale, false)
        }
    }
    at := offset + origin * scale
    for edge in *c.path_edges {
        edge = {point(c, at + edge.a), point(c, at + edge.b)}
    }
    path_boundaries(*c)
    path_offset(*c, -0.5 / pixel_scale(c), true)
    previous_material := c.state.material
    c.state.material = render.Material.Texture
    _ = path_fill_edges(*c, rgba)
    path_fringe(*c, rgba)
    c.state.material = previous_material
}

fun path_endpoint_sift(values: *list[PathEndpoint], root, count: int) {
    for root * 2 + 1 < count {
        child := root * 2 + 1
        if child + 1 < count && values[child].x < values[child + 1].x {
            child += 1
        }
        if values[root].x >= values[child].x {
            return
        }
        values[root], values[child] = values[child], values[root]
        root = child
    }
}

fun path_endpoint_sort(values: *list[PathEndpoint]) {
    start := values.len / 2
    for start > 0 {
        start -= 1
        path_endpoint_sift(*values, start, values.len)
    }
    end := values.len - 1
    for end > 0 {
        values[0], values[end] = values[end], values[0]
        path_endpoint_sift(*values, 0, end)
        end -= 1
    }
}

fun path_endpoint_index(c: *Canvas, before: bool) {
    if before {
        c.path_ends.clear()
        for i, edge in &c.path_boundary {
            c.path_ends.push({edge.b.x, i})
        }
        path_endpoint_sort(*c.path_ends)
    } else {
        c.path_starts.clear()
        for i, edge in &c.path_boundary {
            c.path_starts.push({edge.a.x, i})
        }
        path_endpoint_sort(*c.path_starts)
    }
}

fun path_neighbor(c: &Canvas, index: int, before: bool) -> int {
    if before {
        return path_neighbor_in(c, index, true, c.path_ends)
    }
    return path_neighbor_in(c, index, false, c.path_starts)
}

fun path_neighbor_linear(c: &Canvas, index: int, before: bool) -> int {
    edge := c.path_boundary[index]
    direction := edge.b - edge.a
    endpoint := before ? edge.a : edge.b
    best := -1
    score: f32 = -2
    nearest: f32 = 0.001
    for i, other in &c.path_boundary {
        if i == index {
            continue
        }
        match := before ? other.b : other.a
        distance := math.length(match - endpoint)
        if distance > nearest {
            continue
        }
        d := other.b - other.a
        alignment := math.dot(direction, d) / (math.length(direction) * math.length(d))
        // A nearby short arc endpoint is not the same topological vertex.
        // Prefer the exact/closest match before choosing a continuation angle.
        if best < 0 || distance < nearest || alignment > score {
            nearest = distance
            score = alignment
            best = i
        }
    }
    return best
}
