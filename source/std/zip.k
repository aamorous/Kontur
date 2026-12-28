// std:zip — сжатие deflate, то же, что в .zip, .gz и .png: сжать, распаковать, архивы .zip.
//   z := zip.gzip(text)                          // как файл .gz (gunzip, 7-Zip его откроют)
//   back := zip.gunzip(z)?
//   files := zip.read(os.read_file("assets.zip")?)?
//   for f in files { fmt.println("{f.name}: {f.data.len} байт") }
//   os.write_file("out.zip", zip.write(files))?
// deflate / inflate — сам поток deflate; zlib / unzlib — с заголовком zlib (внутри png).
// В архивах .zip — сжатые (deflate) и несжатые файлы; zip64 (файлы больше 4 ГБ) — нет.
package zip

pub struct File {
    pub name: string                           // путь внутри архива: "levels/1.json"
    pub data: string
}

// Размеры и смещения архивов заданы в байтах. Граница блока может
// оказаться внутри случайной последовательности UTF-8. Проверка границ
// строки сохраняется, а проверка целой буквы для двоичных данных не нужна.
fun byte_range(data: &string, first, last: int) -> &string {
    unsafe {
        return data[first..last]
    }
}

// Сжать (deflate, RFC 1951).
pub fun deflate(data: &string) -> string {
    w: Writer
    compress(*w, data)
    return w.out.take()
}

// Распаковать поток deflate.
pub fun inflate(data: &string, limit: int = 0) -> string or string {
    consumed: int
    return inflate_one(data, limit, *consumed)
}

// The reader fetches bytes only when a symbol needs them. At the end
// there can be padding bits, but no unread complete byte in the buffer.
fun inflate_one(data: &string, limit: int, consumed: *int) -> string or string {
    if limit < 0 {
        return fail "zip: предел распаковки не может быть отрицательным"
    }
    out: string
    b: Bits
    t := tables()
    for {
        last := bits(*b, data, 1)?
        kind := bits(*b, data, 2)?
        if kind == 0 {
            stored(*b, data, *out, limit)?
        } else if kind == 1 {
            lit, dist := fixed()
            codes(*b, data, *out, &lit, &dist, &t, limit)?
        } else if kind == 2 {
            dynamic(*b, data, *out, &t, limit)?
        } else {
            return fail "zip: неизвестный вид блока"
        }
        if last == 1 {
            break
        }
    }
    consumed = b.at
    return ok out
}

// Как gzip: заголовок, deflate, контрольная сумма (RFC 1952).
pub fun gzip(data: &string) -> string {
    w: Writer
    put_bytes(*w.out, {0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 255})
    compress(*w, data)
    put32(*w.out, crc32(data))
    put32(*w.out, data.len)
    return w.out.take()
}

pub fun gunzip(data: &string, limit: int = 0) -> string or string {
    if limit < 0 {
        return fail "zip: предел распаковки не может быть отрицательным"
    }
    if data.len == 0 {
        return fail "gzip: это не gzip"
    }
    out: string
    at, members := 0, 0
    for at < data.len {
        members += 1
        if members > 16384 {
            return fail "gzip: слишком много частей"
        }
        remaining := limit == 0 ? 0 : out.len == limit ? 1 : limit - out.len
        size: int
        chunk := gzip_member(byte_range(data, at, data.len), remaining, *size)?
        if limit > 0 && chunk.len > limit - out.len {
            return fail "gzip: превышен предел распаковки"
        }
        if at == 0 {
            out = chunk.take()
        } else {
            out.push(chunk)
        }
        at += size
    }
    return ok out
}

fun gzip_member(data: &string, limit: int, size: *int) -> string or string {
    if data.len < 18 || data[0] != 0x1f || data[1] != 0x8b {
        return fail "gzip: это не gzip"
    }
    if data[2] != 8 {
        return fail "gzip: сжато не deflate"
    }
    flags := int(data[3])
    if (flags & 0xe0) != 0 {
        return fail "gzip: недопустимые флаги заголовка"
    }
    at := 10
    if (flags & 4) != 0 { // FEXTRA
        at += 2 + get16(data, at)
    }
    if (flags & 8) != 0 { // FNAME
        at = after_zero(data, at)
    }
    if (flags & 16) != 0 { // FCOMMENT
        at = after_zero(data, at)
    }
    if (flags & 2) != 0 { // FHCRC
        if at > data.len - 10 || (crc32(byte_range(data, 0, at)) & 0xffff) != get16(data, at) {
            return fail "gzip: повреждён заголовок"
        }
        at += 2
    }
    if at > data.len - 8 {
        return fail "gzip: файл кончился раньше времени"
    }
    used: int
    out := inflate_one(byte_range(data, at, data.len - 8), limit, *used)?
    at += used
    size = at + 8
    if crc32(&out) != get32(data, at) {
        return fail "gzip: контрольная сумма не та — файл испорчен"
    }
    if (out.len & 0xffffffff) != get32(data, at + 4) {
        return fail "gzip: длина не та — файл испорчен"
    }
    return ok out
}

// С заголовком zlib (RFC 1950): так сжато внутри png.
pub fun zlib(data: &string) -> string {
    w: Writer
    put_bytes(*w.out, {0x78, 0x9c})
    compress(*w, data)
    a := adler32(data)
    put_bytes(*w.out, {u8(a >> 24), u8((a >> 16) & 255), u8((a >> 8) & 255), u8(a & 255)})
    return w.out.take()
}

pub fun unzlib(data: &string, limit: int = 0) -> string or string {
    if limit < 0 {
        return fail "zip: предел распаковки не может быть отрицательным"
    }
    if data.len < 6 || (data[0] & 15) != 8 || data[0] >> 4 > 7 || (int(data[0]) * 256 + int(data[1])) % 31 != 0 {
        return fail "zlib: это не zlib"
    }
    if (data[1] & 32) != 0 {
        return fail "zlib: со словарём — не поддерживается"
    }
    used: int
    out := inflate_one(byte_range(data, 2, data.len - 4), limit, *used)?
    if used != data.len - 6 {
        return fail "zlib: лишние данные после блока"
    }
    n := data.len
    want := int(data[n - 4]) << 24 | int(data[n - 3]) << 16 | int(data[n - 2]) << 8 | int(data[n - 1])
    if adler32(&out) != want {
        return fail "zlib: контрольная сумма не та — данные испорчены"
    }
    return ok out
}

// Файлы архива .zip (папки — без файлов в них — пропускаются).
pub fun read(archive: &string, limit: int = 0) -> list[File] or string = entries(archive, limit, false)

// При извлечении на диск сохраняем пустые каталоги и отклоняем ссылки,
// специальные файлы и противоречивые заголовки. Имена проверяет получатель.
pub fun read_tree(archive: &string, limit: int = 67108864) -> list[File] or string = entries(archive, limit, true)

fun entries(archive: &string, limit: int, tree: bool) -> list[File] or string {
    if limit < 0 {
        return fail "zip: предел распаковки не может быть отрицательным"
    }
    total := 0
    files: list[File]
    // конец архива: его оглавление (с конца, перед ним может быть комментарий)
    e := archive.len - 22
    for e >= 0 && (get32(archive, e) != 0x06054b50 || (tree && e + 22 + get16(archive, e + 20) != archive.len)) {
        if archive.len - e > 65557 {
            break
        }
        e -= 1
    }
    if e < 0 || get32(archive, e) != 0x06054b50 {
        return fail "zip: это не архив .zip (нет оглавления)"
    }
    count := get16(archive, e + 10)
    at := get32(archive, e + 16)
    central := at
    packed, names := 0, 0
    if tree && (count > 16384 || get32(archive, e + 4) != 0 || get16(archive, e + 8) != count ||
        e + 22 + get16(archive, e + 20) != archive.len || at + get32(archive, e + 12) != e) {
        return fail "zip: недопустимое оглавление или слишком много файлов"
    }
    for i in 0..count {
        if at + 46 > archive.len || get32(archive, at) != 0x02014b50 {
            return fail "zip: оглавление испорчено"
        }
        method := get16(archive, at + 10)
        crc := get32(archive, at + 16)
        csize := get32(archive, at + 20)
        usize := get32(archive, at + 24)
        nlen := get16(archive, at + 28)
        skip := nlen + get16(archive, at + 30) + get16(archive, at + 32)
        local := get32(archive, at + 42)
        if at + 46 + nlen > archive.len {
            return fail "zip: оглавление испорчено (имя файла за концом архива)"
        }
        name := byte_range(archive, at + 46, at + 46 + nlen)
        directory := nlen > 0 && name[nlen - 1] == '/'
        if tree {
            flags := get16(archive, at + 8)
            kind := get32(archive, at + 38) >> 28
            names += nlen
            packed += csize
            if at + 46 + skip > e || packed > central || nlen > 1024 || names > 4194304 || (flags & 0x2041) != 0 ||
            (kind != 0 && kind != (directory ? 4 : 8)) || (directory && usize != 0) || get16(archive, at + 34) != 0 {
                return fail "zip: недопустимая запись, ссылка или специальный файл"
            }
            if local + 30 + nlen > central || get16(archive, local + 26) != nlen ||
            byte_range(archive, local + 30, local + 30 + nlen) != name || get16(archive, local + 6) != flags ||
            get16(archive, local + 8) != method ||
            ((flags & 8) == 0 && (get32(archive, local + 14) != crc || get32(archive, local + 18) != csize ||
            get32(archive, local + 22) != usize)) {
                return fail "zip: заголовок файла расходится с оглавлением"
            }
        }
        at += 46 + skip
        if csize == 0xffffffff || usize == 0xffffffff || local == 0xffffffff {
            return fail "zip: «{name}» — zip64 (больше 4 ГБ) не поддерживается"
        }
        if directory && !tree {
            continue
        }
        if local + 30 > archive.len || get32(archive, local) != 0x04034b50 {
            return fail "zip: «{name}» — заголовок испорчен"
        }
        from := local + 30 + get16(archive, local + 26) + get16(archive, local + 28)
        if from + csize > (tree ? central : archive.len) {
            return fail "zip: «{name}» — архив обрезан"
        }
        if limit > 0 && usize > limit - total {
            return fail "zip: превышен предел распаковки архива"
        }
        remaining := limit > 0 ? (limit > total ? limit - total : 1) : 0
        raw := byte_range(archive, from, from + csize)
        f: File = {name: (name).clone()}
        if method == 0 {
            if limit > 0 && csize > limit - total {
                return fail "zip: превышен предел распаковки архива"
            }
            f.data = (raw).clone()
        } else if method == 8 {
            used: int
            if tree {
                remaining = usize == 0 ? 1 : usize
            }
            switch result_value in inflate_one(raw, remaining, *used) {
            case fail:
                e2 := result_value

                return fail "zip: «{name}»: {e2}"

            case ok:
                if tree && used != csize {
                    return fail "zip: неверная длина сжатого потока"
                }
                f.data = result_value
            }
        } else {
            return fail "zip: «{name}» сжат способом {method} — есть только deflate и без сжатия"
        }
        if f.data.len != usize || crc32(f.data) != crc {
            return fail "zip: «{name}» — контрольная сумма не та, файл испорчен"
        }
        total += f.data.len
        files.push(f)
    }
    if tree && at != e {
        return fail "zip: размер оглавления не совпадает"
    }
    return ok files
}

// Архив .zip из файлов (каждый сжат, если от этого меньше; имена — UTF-8).
// stored — имена, которые обязаны остаться несжатыми (например resources.arsc
// в APK, уже сжатые ресурсы или данные для прямого mmap).
pub fun write(files: &list[File], stored: &list[string] = {}) -> string {
    out, dir: string
    for f in &files {
        plain := f.data.len <= 5
        for name in &stored {
            if name == f.name {
                plain = true
                break
            }
        }
        packed: string
        if !plain {
            packed = deflate(f.data)
        }
        method := 8
        if plain || packed.len >= f.data.len {
            method = 0
        }
        size := method == 8 ? packed.len : f.data.len
        crc := crc32(f.data)
        offset := out.len
        put32(*out, 0x04034b50)
        put16(*out, 20)
        put16(*out, 0x0800)                                           // имя — UTF-8
        put16(*out, method)
        put16(*out, 0)                                                // время: 00:00
        put16(*out, 0x21)                                             // дата: 1980-01-01
        put32(*out, crc)
        put32(*out, size)
        put32(*out, f.data.len)
        put16(*out, f.name.len)
        put16(*out, 0)
        out.push(f.name)
        if method == 8 {
            out.push(packed)
        } else {
            out.push(f.data)
        }
        put32(*dir, 0x02014b50)
        put16(*dir, 20)
        put16(*dir, 20)
        put16(*dir, 0x0800)
        put16(*dir, method)
        put16(*dir, 0)
        put16(*dir, 0x21)
        put32(*dir, crc)
        put32(*dir, size)
        put32(*dir, f.data.len)
        put16(*dir, f.name.len)
        put16(*dir, 0)
        put16(*dir, 0)
        put16(*dir, 0)
        put16(*dir, 0)
        put32(*dir, 0)
        put32(*dir, offset)
        dir.push(f.name)
    }
    at := out.len
    out.push(dir)
    put32(*out, 0x06054b50)
    put16(*out, 0)
    put16(*out, 0)
    put16(*out, files.len)
    put16(*out, files.len)
    put32(*out, dir.len)
    put32(*out, at)
    put16(*out, 0)
    return out
}

// CRC-32 (та, что в zip, gzip и png).
fun crc_table() -> u32[256] {
    table: u32[256]
    for n in 0..table.len {
        c := u32(n)
        for k in 0..8 {
            c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1
        }
        table[n] = c
    }
    return table
}

const CRC_TABLE = crc_table()

pub fun crc32(data: &string) -> int {
    c := 0xffffffff
    for i in 0..data.len {
        c = int(CRC_TABLE[(c ^ int(data[i])) & 255]) ^ (c >> 8)
    }
    return c ^ 0xffffffff
}

// Adler-32 (та, что в zlib).
pub fun adler32(data: &string) -> int {
    a := 1
    b := 0
    i := 0
    for i < data.len {
        // (по 5552 байта: столько сумм ещё не переполнят — и только потом остаток)
        end := i + 5552 < data.len ? i + 5552 : data.len
        for k in i..end {
            a += int(data[k])
            b += a
        }
        a %= 65521
        b %= 65521
        i = end
    }
    return b << 16 | a
}

// --- распаковка ---------------------------------------------------------------------------

// биты потока: с младшего
struct Bits {
    at: int                             // следующий байт
    buf: int
    n: int                              // битов в buf
}

fun bits(b: *Bits, s: &string, k: int) -> int or string {
    for b.n < k {
        if b.at >= s.len {
            return fail "zip: данные кончились раньше времени"
        }
        b.buf = b.buf | int(s[b.at]) << b.n
        b.at += 1
        b.n += 8
    }
    v := b.buf & ((1 << k) - 1)
    b.buf = b.buf >> k
    b.n -= k
    return ok v
}

// коды Хаффмана: сколько кодов каждой длины, и знаки по порядку кодов
struct Huff {
    count: list[int]
    symbol: list[int]
}

fun build(lens: &list[int], from: int, n: int) -> Huff or string {
    h: Huff
    for i in 0..16 {
        h.count.push(0)
    }
    for i in 0..n {
        h.count[lens[from + i]] += 1
    }
    left := 1
    for l in 1..16 {
        left = left * 2 - h.count[l]
        if left < 0 {
            return fail "zip: неправильные коды Хаффмана"
        }
    }
    offs: list[int] = {0, 0}
    for l in 1..15 {
        offs.push(offs[l] + h.count[l])
    }
    for i in 0..n {
        h.symbol.push(0)
    }
    for i in 0..n {
        l := lens[from + i]
        if l != 0 {
            h.symbol[offs[l]] = i
            offs[l] += 1
        }
    }
    return ok h
}

fun decode(b: *Bits, s: &string, h: &Huff) -> int or string {
    code := 0
    first := 0
    index := 0
    for l in 1..16 {
        if b.n == 0 {
            if b.at >= s.len {
                return fail "zip: данные кончились раньше времени"
            }
            b.buf = int(s[b.at])
            b.at += 1
            b.n = 8
        }
        code = code | (b.buf & 1)
        b.buf = b.buf >> 1
        b.n -= 1
        count := h.count[l]
        if code - first < count {
            return ok h.symbol[index + code - first]
        }
        index += count
        first = (first + count) << 1
        code = code << 1
    }
    return fail "zip: неправильный код"
}

struct Tables {
    lbase: list[int]
    lext: list[int]
    dbase: list[int]
    dext: list[int]
}

fun tables() -> Tables {
    return Tables{
        lbase: {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258},
        lext: {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0},
        dbase: {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577},
        dext: {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13},
    }
}

// блок без сжатия: с начала байта — длина, её дополнение, байты как есть
fun stored(b: *Bits, s: &string, out: *string, limit: int) -> void or string {
    b.buf = 0
    b.n = 0
    if b.at + 4 > s.len {
        return fail "zip: данные кончились раньше времени"
    }
    n := get16(s, b.at)
    if n != get16(s, b.at + 2) ^ 0xffff {
        return fail "zip: блок без сжатия испорчен"
    }
    b.at += 4
    if b.at + n > s.len {
        return fail "zip: данные кончились раньше времени"
    }
    if limit > 0 && n > limit - out.len {
        return fail "zip: превышен предел распаковки"
    }
    out.push(byte_range(s, b.at, b.at + n))
    b.at += n
    return ok
}

fun build_fixed(lens: &list[int], from, count: int) -> Huff {
    switch result_value_1 in build(lens, from, count) {
    case ok:
        value := result_value_1
        return value
    case fail:
        reason := result_value_1
        panic(reason)
    }
}

fun fixed() -> Huff, Huff {
    lens: list[int]
    for i in 0..288 {
        lens.push(i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8)
    }
    for i in 0..30 {
        lens.push(5)
    }
    lit := build_fixed(&lens, 0, 288)
    dist := build_fixed(&lens, 288, 30)
    return lit, dist
}

fun dynamic(b: *Bits, s: &string, out: *string, t: &Tables, limit: int) -> void or string {
    hlit := bits(*b, s, 5)?
    hdist := bits(*b, s, 5)?
    hclen := bits(*b, s, 4)?
    hlit += 257
    hdist += 1
    hclen += 4
    if hlit > 286 || hdist > 30 {
        return fail "zip: неправильный блок"
    }
    order: list[int] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}
    cl: list[int] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}
    for i in 0..hclen {
        v := bits(*b, s, 3)?
        cl[order[i]] = v
    }
    lencode := build(&cl, 0, 19)?
    lens: list[int]
    for i in 0..hlit + hdist {
        lens.push(0)
    }
    idx := 0
    for idx < hlit + hdist {
        sym := decode(*b, s, &lencode)?
        if sym < 16 {
            lens[idx] = sym
            idx += 1
            continue
        }
        v := 0
        rep := 0
        if sym == 16 {
            if idx == 0 {
                return fail "zip: повтор без того, что повторять"
            }
            v = lens[idx - 1]
            r := bits(*b, s, 2)?
            rep = 3 + r
        } else if sym == 17 {
            r := bits(*b, s, 3)?
            rep = 3 + r
        } else {
            r := bits(*b, s, 7)?
            rep = 11 + r
        }
        if idx + rep > hlit + hdist {
            return fail "zip: неправильный блок"
        }
        for k in 0..rep {
            lens[idx] = v
            idx += 1
        }
    }
    if lens[256] == 0 {
        return fail "zip: в блоке нет кода конца"
    }
    lit := build(&lens, 0, hlit)?
    dist := build(&lens, hlit, hdist)?
    return codes(*b, s, *out, &lit, &dist, t, limit)
}

fun codes(b: *Bits, s: &string, out: *string, lit: &Huff, dist: &Huff, t: &Tables, limit: int) -> void or string {
    for {
        sym := decode(*b, s, lit)?
        if sym < 256 {
            if limit > 0 && out.len >= limit {
                return fail "zip: превышен предел распаковки"
            }
            out.push(u8(sym))
        } else if sym == 256 {
            return ok
        } else {
            sym -= 257
            if sym >= 29 {
                return fail "zip: неправильная длина"
            }
            ext := bits(*b, s, t.lext[sym])?
            n := t.lbase[sym] + ext
            ds := decode(*b, s, dist)?
            if ds >= 30 {
                return fail "zip: неправильное расстояние"
            }
            de := bits(*b, s, t.dext[ds])?
            d := t.dbase[ds] + de
            if d > out.len {
                return fail "zip: ссылка назад дальше начала"
            }
            start := out.len - d
            if limit > 0 && n > limit - out.len {
                return fail "zip: превышен предел распаковки"
            }
            for k in 0..n {
                c := out[start + k]
                out.push(c)
            }
        }
    }
    return ok
}

// --- сжатие -------------------------------------------------------------------------------

// биты на выход: с младшего
struct Writer {
    out: string
    buf: int
    n: int
}

fun put(w: *Writer, v: int, k: int) {
    w.buf = w.buf | v << w.n
    w.n += k
    for w.n >= 8 {
        w.out.push(u8(w.buf & 255))
        w.buf = w.buf >> 8
        w.n -= 8
    }
}

fun flush_bits(w: *Writer) {
    if w.n > 0 {
        w.out.push(u8(w.buf & 255))
    }
    w.buf = 0
    w.n = 0
}

// LZ77: повторы ищутся по трём первым байтам (цепочки в окне 32 КБ), остальное — буквы;
// потом блоками по 16 тысяч — свои коды Хаффмана (или без сжатия, если так меньше)
fun compress(w: *Writer, data: &string) {
    n := data.len
    if n == 0 {
        put(*w, 1, 1)
        put(*w, 0, 2)
        flush_bits(*w)
        put_bytes(*w.out, {0, 0, 0xff, 0xff})
        return
    }
    // The history ring is addressable only up to n for short inputs.
    // Smaller power-of-two hash tables avoid 64K initial writes per tiny file.
    table := 256
    for table < n && table < 32768 {
        table *= 2
    }
    head: list[int]
    head.reserve(table)
    for i in 0..table {
        head.push(-1)
    }
    prev: list[int]
    size := n < 32768 ? n : 32768
    prev.reserve(size)
    for i in 0..size {
        prev.push(-1)
    }
    lens: list[int] // 0 — буква (в vals), иначе длина повтора
    vals: list[int] // буква или расстояние
    count := n < 16384 ? n : 16384
    lens.reserve(count)
    vals.reserve(count)
    t := tables()
    start, i := 0, 0
    for i < n {
        best := 0
        dist := 0
        if i + 3 <= n {
            h := hash3(data, i) & (table - 1)
            j := head[h]
            chain := 0
            for j >= 0 && i - j <= 32768 && chain < 64 {
                if best == 0 || (i + best < n && data[j + best] == data[i + best]) {
                    k := 0
                    for k < 258 && i + k < n && data[j + k] == data[i + k] {
                        k += 1
                    }
                    if k > best {
                        best = k
                        dist = i - j
                        if k >= 128 {
                            break
                        }
                    }
                }
                j = prev[j & 32767]
                chain += 1
            }
        }
        if best >= 3 {
            lens.push(best)
            vals.push(dist)
            for k in 0..best {
                if i + 3 <= n {
                    h := hash3(data, i) & (table - 1)
                    prev[i & 32767] = head[h]
                    head[h] = i
                }
                i += 1
            }
        } else {
            lens.push(0)
            vals.push(int(data[i]))
            if i + 3 <= n {
                h := hash3(data, i) & (table - 1)
                prev[i & 32767] = head[h]
                head[h] = i
            }
            i += 1
        }
        // Retain the sliding dictionary across blocks, never the tokens
        // for the full file. Flush exactly at the old block boundaries.
        if lens.len == 16384 || i == n {
            block(*w, data, &lens, &vals, 0, lens.len, start, i, i == n, &t)
            lens.clear()
            vals.clear()
            start = i
        }
    }
}

fun hash3(s: &string, i: int) -> int {
    return (int(s[i]) << 10 ^ int(s[i + 1]) << 5 ^ int(s[i + 2])) & 32767
}

// длина повтора — её код (257..285) и сколько бит после; расстояние — так же
fun len_code(t: &Tables, n: int) -> int {
    c := 28
    for c > 0 && t.lbase[c] > n {
        c -= 1
    }
    return c
}

fun dist_code(t: &Tables, d: int) -> int {
    c := 29
    for c > 0 && t.dbase[c] > d {
        c -= 1
    }
    return c
}

fun block(w: *Writer, data: &string, lens: &list[int], vals: &list[int], a: int, b: int, start: int, end: int, last: bool, t: &Tables) {
    lf: list[int]
    for i in 0..286 {
        lf.push(0)
    }
    df: list[int]
    for i in 0..30 {
        df.push(0)
    }
    for k in a..b {
        if lens[k] == 0 {
            lf[vals[k]] += 1
        } else {
            lf[257 + len_code(t, lens[k])] += 1
            df[dist_code(t, vals[k])] += 1
        }
    }
    lf[256] = 1
    ll := huff_lens(&lf, 15)
    dl := huff_lens(&df, 15)
    if count_used(&dl) == 0 { // (хотя бы один код расстояния)
        dl[0] = 1
    }
    nlit := 286
    for nlit > 257 && ll[nlit - 1] == 0 {
        nlit -= 1
    }
    ndist := 30
    for ndist > 1 && dl[ndist - 1] == 0 {
        ndist -= 1
    }
    // длины обоих кодов подряд — повторы сжаты (16, 17, 18)
    all: list[int]
    for i in 0..nlit {
        all.push(ll[i])
    }
    for i in 0..ndist {
        all.push(dl[i])
    }
    rs: list[int] // знак 0..18
    rx: list[int] // его биты после
    i := 0
    for i < all.len {
        v := all[i]
        run := 1
        for i + run < all.len && all[i + run] == v {
            run += 1
        }
        if v == 0 && run >= 3 {
            r := run < 138 ? run : 138
            if r <= 10 {
                rs.push(17)
                rx.push(r - 3)
            } else {
                rs.push(18)
                rx.push(r - 11)
            }
            i += r
        } else if v != 0 && run >= 4 {
            rs.push(v)
            rx.push(0)
            r := run - 1 < 6 ? run - 1 : 6
            rs.push(16)
            rx.push(r - 3)
            i += 1 + r
        } else {
            rs.push(v)
            rx.push(0)
            i += 1
        }
    }
    cf: list[int]
    for k in 0..19 {
        cf.push(0)
    }
    for s in &rs {
        cf[s] += 1
    }
    cl := huff_lens(&cf, 7)
    order: list[int] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15}
    nclen := 19
    for nclen > 4 && cl[order[nclen - 1]] == 0 {
        nclen -= 1
    }
    // сколько выйдет бит — и не меньше ли без сжатия
    cost := 3 + 5 + 5 + 4 + 3 * nclen
    for k in 0..rs.len {
        cost += cl[rs[k]] + (rs[k] == 16 ? 2 : rs[k] == 17 ? 3 : rs[k] == 18 ? 7 : 0)
    }
    for k in a..b {
        if lens[k] == 0 {
            cost += ll[vals[k]]
        } else {
            c := len_code(t, lens[k])
            dc := dist_code(t, vals[k])
            cost += ll[257 + c] + t.lext[c] + dl[dc] + t.dext[dc]
        }
    }
    cost += ll[256]
    raw := end - start
    if cost >= (raw + 5) * 8 && raw <= 65535 {
        put(*w, last ? 1 : 0, 1)
        put(*w, 0, 2)
        flush_bits(*w)
        put16(*w.out, raw)
        put16(*w.out, raw ^ 0xffff)
        w.out.push(byte_range(data, start, end))
        return
    }
    lc := codes_of(&ll)
    dc := codes_of(&dl)
    cc := codes_of(&cl)
    put(*w, last ? 1 : 0, 1)
    put(*w, 2, 2)
    put(*w, nlit - 257, 5)
    put(*w, ndist - 1, 5)
    put(*w, nclen - 4, 4)
    for k in 0..nclen {
        put(*w, cl[order[k]], 3)
    }
    for k in 0..rs.len {
        s := rs[k]
        put(*w, cc[s], cl[s])
        if s == 16 {
            put(*w, rx[k], 2)
        }
        if s == 17 {
            put(*w, rx[k], 3)
        }
        if s == 18 {
            put(*w, rx[k], 7)
        }
    }
    for k in a..b {
        if lens[k] == 0 {
            put(*w, lc[vals[k]], ll[vals[k]])
        } else {
            c := len_code(t, lens[k])
            put(*w, lc[257 + c], ll[257 + c])
            put(*w, lens[k] - t.lbase[c], t.lext[c])
            d := dist_code(t, vals[k])
            put(*w, dc[d], dl[d])
            put(*w, vals[k] - t.dbase[d], t.dext[d])
        }
    }
    put(*w, lc[256], ll[256])
    if last {
        flush_bits(*w)
    }
}

fun count_used(ls: &list[int]) -> int {
    n := 0
    for l in &ls {
        if l > 0 {
            n += 1
        }
    }
    return n
}

// длины кодов Хаффмана по частотам (не длиннее limit: иначе частоты сглаживаются и заново)
fun huff_lens(freq: &list[int], limit: int) -> list[int] {
    f := freq.clone()
    for {
        ls := tree_lens(&f)
        longest := 0
        for l in &ls {
            if l > longest {
                longest = l
            }
        }
        if longest <= limit {
            return ls
        }
        for k in 0..f.len {
            if f[k] > 0 {
                f[k] = f[k] / 2 + 1
            }
        }
    }
    return f
}

// дерево Хаффмана: два самых редких — в один узел, пока не останется один; длина — глубина
fun tree_lens(freq: &list[int]) -> list[int] {
    n := freq.len
    ls: list[int]
    for i in 0..n {
        ls.push(0)
    }
    weight: list[int]
    parent: list[int]
    alive: list[int]
    for i in 0..n {
        if freq[i] > 0 {
            weight.push(freq[i])
            parent.push(-1)
            alive.push(weight.len - 1)
        }
    }
    leaves := weight.len
    if leaves == 0 {
        return ls
    }
    if leaves == 1 {
        for i in 0..n {
            if freq[i] > 0 {
                ls[i] = 1
            }
        }
        return ls
    }
    for alive.len > 1 {
        a := smallest(&weight, &alive)
        x := alive[a]
        alive[a] = alive[alive.len - 1]
        _ = alive.pop()
        b := smallest(&weight, &alive)
        y := alive[b]
        weight.push(weight[x] + weight[y])
        parent.push(-1)
        parent[x] = weight.len - 1
        parent[y] = weight.len - 1
        alive[b] = weight.len - 1
    }
    leaf := 0
    for i in 0..n {
        if freq[i] > 0 {
            d := 0
            k := leaf
            for parent[k] >= 0 {
                k = parent[k]
                d += 1
            }
            ls[i] = d
            leaf += 1
        }
    }
    return ls
}

fun smallest(weight: &list[int], alive: &list[int]) -> int {
    best := 0
    for k in 1..alive.len {
        if weight[alive[k]] < weight[alive[best]] {
            best = k
        }
    }
    return best
}

// коды по длинам (как велит RFC 1951), уже задом наперёд: пишутся с младшего бита
fun codes_of(ls: &list[int]) -> list[int] {
    count: list[int]
    for k in 0..16 {
        count.push(0)
    }
    for l in &ls {
        if l > 0 {
            count[l] += 1
        }
    }
    next: list[int] = {0}
    code := 0
    for b in 1..16 {
        code = (code + count[b - 1]) << 1
        next.push(code)
    }
    out: list[int]
    for l in &ls {
        if l == 0 {
            out.push(0)
            continue
        }
        c := next[l]
        next[l] += 1
        r := 0
        for k in 0..l {
            r = r << 1 | (c & 1)
            c = c >> 1
        }
        out.push(r)
    }
    return out
}

// --- байты ------------------------------------------------------------------------------

fun get16(s: &string, at: int) -> int {
    if at < 0 || at + 2 > s.len {
        return 0
    }
    return int(s[at]) | int(s[at + 1]) << 8
}

fun get32(s: &string, at: int) -> int {
    if at < 0 || at + 4 > s.len {
        return 0
    }
    return int(s[at]) | int(s[at + 1]) << 8 | int(s[at + 2]) << 16 | int(s[at + 3]) << 24
}

fun put16(s: *string, v: int) {
    s.push(u8(v & 255))
    s.push(u8((v >> 8) & 255))
}

fun put32(s: *string, v: int) {
    put16(*s, v & 0xffff)
    put16(*s, (v >> 16) & 0xffff)
}

fun put_bytes(s: *string, bs: &list[u8]) {
    for b in &bs {
        s.push(b)
    }
}

fun after_zero(s: &string, at: int) -> int {
    i := at
    for i < s.len && s[i] != 0 {
        i += 1
    }
    return i + 1
}
