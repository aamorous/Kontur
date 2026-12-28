// Paths share immutable parts for the lifetime of their compiler arena.
// Copy the complete vector once; native storage owns its arena allocation.
@safe extern fun kc_path_parts_count(parts: int) -> int

@safe extern fun kc_path_parts_read(parts, index: int) -> int

@safe extern fun kc_path_parts_allocate(count: int) -> int

@safe extern fun kc_path_parts_write(parts, index, text: int)

export fun kc_append_path_parts(parts, text: int) -> int {
    count := kc_path_parts_count(parts)
    output := kc_path_parts_allocate(count + 1)
    for index in 0..count {
        kc_path_parts_write(output, index, kc_path_parts_read(parts, index))
    }
    kc_path_parts_write(output, count, text)
    return output
}

