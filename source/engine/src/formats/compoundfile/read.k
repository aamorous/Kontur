// Bounded read-only CFB/OLE2 stream access (MS-CFB). No extraction to disk.
package compoundfile

import "std:binary"
import "std:strings"

const End: u32 = 0xfffffffe
const Free: u32 = 0xffffffff

fun sector(source: &string, id: u32, size: int) -> string or string {
    if source.len < size || u64(id) >= u64(source.len / size - 1) {
        return fail "CFB: сектор за концом файла"
    }
    at := (int(id) + 1) * size
    return ok source[at..at + size].clone()
}

fun chain(source: &string, fat: &list[u32], start: u32, width, base, expected, limit: int) -> string or string {
    out: string
    seen: map[u32, bool]
    id := start
    for id != End {
        if (seen.get(id) or false) || id >= u32(fat.len) {
            return fail "CFB: цикл или неверный индекс цепочки"
        }
        seen[id] = true
        if u64(id) * u64(width) + u64(base) + u64(width) > u64(source.len) {
            return fail "CFB: цепочка за концом данных"
        }
        at := int(id) * width + base
        take := expected >= 0 && expected - out.len < width ? expected - out.len : width
        if take < 0 || take > limit - out.len {
            return fail "CFB: превышен предел чтения"
        }
        out.push(source[at..at + take])
        id = fat[int(id)]
        if expected >= 0 && out.len == expected {
            break
        }
    }
    if expected >= 0 && out.len != expected {
        return fail "CFB: оборван поток"
    }
    return ok out
}

fun name_at(directory: &string, index: int) -> string or string {
    at := index * 128
    if index < 0 || at + 128 > directory.len {
        return fail "CFB: неверный узел каталога"
    }
    length := int(binary.read_u16_le(directory, at + 64)?)
    if length < 2 || length > 64 || length % 2 != 0 {
        return fail "CFB: неверное имя потока"
    }
    out: string
    for k in 0..length / 2 - 1 {
        unit := binary.read_u16_le(directory, at + k * 2)?
        if unit == 0 || unit >= 0xd800 && unit <= 0xdfff {
            return fail "CFB: неподдерживаемое имя потока"
        }
        out.push(rune(unit))
    }
    return ok out
}

fun find(directory: &string, first: u32, name: &string) -> int or string {
    pending: list[u32] = {first}
    seen: map[u32, bool]
    for pending.len > 0 {
        id := pending.pop() or return fail "CFB: пустая очередь каталога"
        if id == Free {
            continue
        }
        if id >= u32(directory.len / 128) || (seen.get(id) or false) {
            return fail "CFB: повреждено дерево каталога"
        }
        seen[id] = true
        at := int(id) * 128
        if strings.to_lower(name_at(directory, int(id))?) == strings.to_lower(name) {
            return ok int(id)
        }
        pending.push(binary.read_u32_le(directory, at + 68)?)
        pending.push(binary.read_u32_le(directory, at + 72)?)
    }
    return fail "CFB: нет потока {name}"
}

pub fun read_stream(source, path: &string, limit: int = 128 * 1024 * 1024) -> string or string {
    if limit < 1 || source.len < 512 || source.len > limit || !source.starts("\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1") {
        return fail "CFB: неверный или слишком большой контейнер"
    }
    shift := int(binary.read_u16_le(source, 30)?)
    if binary.read_u16_le(source, 28)? != 0xfffe || (shift != 9 && shift != 12) || binary.read_u16_le(source, 32)? != 6 {
        return fail "CFB: неподдерживаемая организация секторов"
    }
    width := 1 << shift
    if source.len < width {
        return fail "CFB: оборван заголовочный сектор"
    }
    fat_count := int(binary.read_u32_le(source, 44)?)
    if fat_count < 1 || fat_count > source.len / width {
        return fail "CFB: неверное число таблиц FAT"
    }
    ids: list[u32]
    for i in 0..109 {
        id := binary.read_u32_le(source, 76 + i * 4)?
        if id != Free {
            ids.push(id)
        }
    }
    next := binary.read_u32_le(source, 68)?
    count := int(binary.read_u32_le(source, 72)?)
    if count > source.len / width {
        return fail "CFB: неверная длина DIFAT"
    }
    seen: map[u32, bool]
    for _ in 0..count {
        if (seen.get(next) or false) {
            return fail "CFB: цикл DIFAT"
        }
        seen[next] = true
        data := sector(source, next, width)?
        for j in 0..width / 4 - 1 {
            id := binary.read_u32_le(&data, j * 4)?
            if id != Free {
                ids.push(id)
            }
        }
        next = binary.read_u32_le(&data, width - 4)?
    }
    if ids.len != fat_count {
        return fail "CFB: число секторов FAT не совпало"
    }
    fat: list[u32]
    for id in &ids {
        data := sector(source, id, width)?
        for i in 0..width / 4 {
            fat.push(binary.read_u32_le(&data, i * 4)?)
        }
    }
    directory := chain(source, &fat, binary.read_u32_le(source, 48)?, width, width, -1, limit)?
    if directory.len < 128 || directory[66] != 5 {
        return fail "CFB: нет корневого каталога"
    }
    node := 0
    components := strings.split(path, "/")
    for i, component in &components {
        if component == "" || components.len > 32 {
            return fail "CFB: неверный путь потока"
        }
        child := binary.read_u32_le(&directory, node * 128 + 76)?
        node = find(&directory, child, component)?
        if directory[node * 128 + 66] != (i + 1 == components.len ? 2 : 1) {
            return fail "CFB: путь не является потоком"
        }
    }
    size := binary.read_u64_le(&directory, node * 128 + 120)?
    if size > u64(limit) {
        return fail "CFB: поток больше предела чтения"
    }
    if size == 0 {
        return ok ""
    }
    start := binary.read_u32_le(&directory, node * 128 + 116)?
    cutoff := int(binary.read_u32_le(source, 56)?)
    if cutoff != 4096 {
        return fail "CFB: неверный порог мини-потока"
    }
    if size >= u64(cutoff) {
        return chain(source, &fat, start, width, width, int(size), limit)
    }
    mini_count := int(binary.read_u32_le(source, 64)?)
    if mini_count > limit / width {
        return fail "CFB: таблица мини-секторов больше предела чтения"
    }
    table := chain(source, &fat, binary.read_u32_le(source, 60)?, width, width, mini_count * width, limit)?
    mini: list[u32]
    for i in 0..table.len / 4 {
        mini.push(binary.read_u32_le(&table, i * 4)?)
    }
    root_size := binary.read_u64_le(&directory, 120)?
    if root_size > u64(limit) {
        return fail "CFB: корневой мини-поток больше предела чтения"
    }
    root := chain(source, &fat, binary.read_u32_le(&directory, 116)?, width, width, int(root_size), limit)?
    return chain(&root, &mini, start, 64, 0, int(size), limit)
}
