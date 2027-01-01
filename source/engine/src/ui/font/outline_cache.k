package font

import "std:math"
import "shape"
import "engine:internal/render"

const MaxOutlineEntries = 256
const MaxOutlineVertices = 196608
const MaxOutlineIndices = 393216

struct OutlineMesh {
    atlas: render.Texture
    first, count, touched, vertices, indices: int
    weight, bucket: f32
    mesh: shape.CoverageMesh
}

// Each painter owns its cache. Atlas generation distinguishes font reloads.
pub struct OutlineCache {
    enabled, atlas_only: bool
    entries: list[OutlineMesh]
    vertices, indices, clock, vertex_limit, index_limit: int
    work: shape.Canvas
}

pub fun outline_cache(vertex_limit, index_limit: int) -> OutlineCache {
    return {vertex_limit: vertex_limit, index_limit: index_limit}
}

pub fun outline_cache_size(cache: &OutlineCache) -> int, int {
    return cache.vertices, cache.indices
}

fun outline_bucket(scale: f32) -> f32 {
    return f32(math.pow(f64(2), math.ceil(math.log2(f64(scale)) * 8) / 8))
}

fun cached_outline(cache: *OutlineCache, canvas: *shape.Canvas, geometry: &Geometry,
    span: &OutlineRange, atlas: &render.Texture, pen: &vec2, scale, physical, weight: f32, rgba: u32, requested_bucket: f32 = 0) -> int? {
    if atlas == (render.Texture{}) || !(physical > 2 && physical <= 128) || rgba >> 24 != 255 {
        return none
    }
    bucket := requested_bucket > 0 ? requested_bucket : outline_bucket(physical)
    found := -1
    for i, entry in &cache.entries {
        if entry.atlas == atlas && entry.first == span.first && entry.count == span.count &&
        entry.weight == weight && entry.bucket == bucket {
            found = i
            break
        }
    }
    if found < 0 {
        vertex_limit := cache.vertex_limit > 0 ? cache.vertex_limit : MaxOutlineVertices
        index_limit := cache.index_limit > 0 ? cache.index_limit : MaxOutlineIndices
        shape.begin(*cache.work)
        shape.fill_path_rgba8(*cache.work, geometry.commands[span.first..span.first + span.count],
            0xffffffff, {}, bucket, weight)
        retained := shape.retain_coverage(cache.work, bucket, vertex_limit, index_limit)
        if retained == none {
            cache.work = shape.empty_canvas()
            return none
        }
        mesh := retained or return none
        vertices, indices := shape.coverage_size(&mesh)
        for cache.entries.len >= MaxOutlineEntries || cache.vertices + vertices > vertex_limit ||
        cache.indices + indices > index_limit {
            oldest := 0
            for i in 1..cache.entries.len {
                if cache.entries[i].touched < cache.entries[oldest].touched {
                    oldest = i
                }
            }
            cache.vertices -= cache.entries[oldest].vertices
            cache.indices -= cache.entries[oldest].indices
            _ = cache.entries.remove(oldest)
        }
        cache.vertices += vertices
        cache.indices += indices
        cache.entries.push({atlas: atlas, first: span.first, count: span.count, weight: weight, bucket: bucket,
            vertices: vertices, indices: indices, mesh: mesh.take()})
        found = cache.entries.len - 1
    }
    cache.clock += 1
    cache.entries[found].touched = cache.clock
    return shape.draw_coverage(*canvas, cache.entries[found].mesh, rgba, pen, scale)
}
