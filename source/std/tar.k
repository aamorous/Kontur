// Bounded POSIX USTAR / legacy v7 archives. Names are portable relative paths.
// Links, devices, sparse files, base-256 numbers, GNU and PAX extensions fail.
// Extraction returns bytes only: this package never follows filesystem links.
package tar

import "std:strings"

pub struct Limits {
    pub archive_bytes, entry_bytes, total_bytes, entries, name_bytes: int
}

pub fun default_limits() -> Limits {
    return Limits{
        archive_bytes: 67108864, entry_bytes: 16777216, total_bytes: 67108864, entries: 4096, name_bytes: 255
    }
}

pub enum Kind u8 {
    File
    Directory
}

pub struct Entry {
    pub name: string
    pub kind: Kind
    pub offset, size, mode, uid, gid, mtime: int
}

pub struct Archive {
    pub source: string
    pub entries: list[Entry]
    pub total: int
}

pub struct File {
    pub name, data: string
    pub is_dir: bool
    pub mode, uid, gid, mtime: int
}

fun valid_limits(limits: &Limits) -> bool {
    return limits.archive_bytes >= 1024 && limits.entry_bytes >= 0 && limits.total_bytes >= 0 && limits.entries >= 0 && limits.name_bytes > 0
}

// A conservative shared Windows/POSIX path policy. This validates archive
// names, not an existing destination tree; callers writing files must use a
// trusted new directory and must not follow links in any destination component.
pub fun safe_name(name: &string, limit: int = 255) -> bool {
    if name == "" || limit < 1 || name.len > limit || name.starts("/") || !strings.valid_utf8(name) {
        return false
    }
    for c in &name {
        if c < 32 || c == 127 || c == '\\' || c == ':' || c == '<' || c == '>' || c == '"' || c == '|' || c == '?' || c == '*' {
            return false
        }
    }
    path := name.ends("/") ? name[0..name.len - 1] : name
    if path == "" {
        return false
    }
    for part in &strings.split(path, "/") {
        if part == "" || part == "." || part == ".." || part.ends(".") || part.ends(" ") {
            return false
        }
        lower := strings.to_lower(part)
        dot := strings.index(&lower, ".") or lower.len
        stem := lower[0..dot]
        if stem == "con" || stem == "nul" || stem == "aux" || stem == "prn" || stem == "conin$" || stem == "conout$" {
            return false
        }
        if stem.starts("com") || stem.starts("lpt") {
            suffix := stem[3..]
            if (suffix.len == 1 && suffix[0] >= '0' && suffix[0] <= '9') || suffix == "¹" || suffix == "²" || suffix == "³" {
                return false
            }
        }
    }
    return true
}

fun check_entry(entries: &list[Entry], name: &string, is_dir: bool, size, total: int, limits: &Limits) -> void or string {
    if !safe_name(name, limits.name_bytes) {
        return fail "tar: unsafe entry name"
    }
    if size < 0 || size > limits.entry_bytes || size > limits.total_bytes - total || entries.len >= limits.entries {
        return fail "tar: entry or total limit exceeded"
    }
    key := strings.to_lower(name.ends("/") ? name[0..name.len - 1] : name)
    for old in &entries {
        previous := strings.to_lower(old.name.ends("/") ? old.name[0..old.name.len - 1] : old.name)
        if previous == key {
            return fail "tar: duplicate entry or file/directory alias"
        }
        if (old.kind == Kind.File && key.starts("{previous}/")) || (!is_dir && previous.starts("{key}/")) {
            return fail "tar: file/directory conflict"
        }
    }
    return ok
}

fun octal(data: &string, from, width: int) -> int or string {
    value := 0
    seen, ended := false, false
    for i in from..from + width {
        c := data[i]
        if c == ' ' || c == 0 {
            if seen || c == 0 {
                ended = true
            }
            continue
        }
        // At most twelve octal digits: the largest field fits in int.
        if ended || c < '0' || c > '7' {
            return fail "tar: invalid octal field (base-256 is unsupported)"
        }
        value = value * 8 + int(c - '0')
        seen = true
    }
    return ok value
}

fun field(data: &string, from, width: int) -> string or string {
    end := from
    for end < from + width && data[end] != 0 {
        end += 1
    }
    if !zero(data, end, from + width) {
        return fail "tar: data after a name field terminator"
    }
    unsafe {
        return ok data[from..end].clone()
    }
}

fun zero(data: &string, from, to: int) -> bool {
    for i in from..to {
        if data[i] != 0 {
            return false
        }
    }
    return true
}

pub fun read(data: &string, limits: Limits = default_limits()) -> Archive or string {
    if !valid_limits(limits) {
        return fail "tar: invalid limits"
    }
    if data.len < 1024 || data.len > limits.archive_bytes || data.len % 512 != 0 {
        return fail "tar: archive size or alignment is invalid"
    }
    out: Archive
    at := 0
    for at <= data.len - 512 {
        if zero(data, at, at + 512) {
            if at > data.len - 1024 || !zero(data, at, data.len) {
                return fail "tar: truncated terminator or data after terminator"
            }
            out.source = data.clone()
            return ok out
        }
        checksum := octal(data, at + 148, 8)?
        sum := 0
        for i in 0..512 {
            sum += i >= 148 && i < 156 ? 32 : int(data[at + i])
        }
        if checksum != sum {
            return fail "tar: header checksum mismatch"
        }
        ustar := data[at + 257..at + 263] == "ustar\x00" && data[at + 263..at + 265] == "00"
        if !ustar && !zero(data, at + 257, at + 512) {
            return fail "tar: unsupported header (expected USTAR or v7)"
        }
        kind := data[at + 156]
        is_dir := kind == '5'
        if kind != 0 && kind != '0' && !is_dir {
            return fail "tar: links, devices, sparse, GNU and PAX entries are unsupported"
        }
        if !zero(data, at + 157, at + 257) {
            return fail "tar: link target on an ordinary entry"
        }
        name := field(data, at, 100)?
        if ustar {
            prefix := field(data, at + 345, 155)?
            if prefix != "" {
                name = "{prefix}/{name}".clone()
            }
            major := octal(data, at + 329, 8)?
            minor := octal(data, at + 337, 8)?
            if major != 0 || minor != 0 {
                return fail "tar: device numbers on an ordinary entry"
            }
        }
        if is_dir && !name.ends("/") {
            name.push("/")
        }
        if !is_dir && name.ends("/") {
            return fail "tar: regular file has a directory name"
        }
        size := octal(data, at + 124, 12)?
        mode := octal(data, at + 100, 8)?
        uid := octal(data, at + 108, 8)?
        gid := octal(data, at + 116, 8)?
        mtime := octal(data, at + 136, 12)?
        if is_dir && size != 0 {
            return fail "tar: directory contains data"
        }
        check_entry(out.entries, &name, is_dir, size, out.total, limits)?
        from := at + 512
        if size > data.len - from {
            return fail "tar: truncated entry"
        }
        blocks := (size + 511) / 512
        if blocks > (data.len - from) / 512 {
            return fail "tar: truncated padding"
        }
        next := from + blocks * 512
        if !zero(data, from + size, next) {
            return fail "tar: nonzero entry padding"
        }
        out.entries.push({name: name, kind: is_dir ? Kind.Directory : Kind.File, offset: from, size: size, mode: mode, uid: uid, gid: gid, mtime: mtime})
        out.total += size
        at = next
    }
    return fail "tar: missing two-block terminator"
}

// Exact entry bytes, including NUL. Directory entries produce an empty string.
pub fun extract(archive: &Archive, index: int) -> string or string {
    if index < 0 || index >= archive.entries.len {
        return fail "tar: entry index is outside the archive"
    }
    entry := &archive.entries[index]
    if entry.offset < 0 || entry.offset > archive.source.len || entry.size < 0 || entry.size > archive.source.len - entry.offset {
        return fail "tar: invalid entry range"
    }
    unsafe {
        return ok archive.source[entry.offset..entry.offset + entry.size].clone()
    }
}

fun put_field(out: *string, value: &string, width: int) {
    out.push(value)
    for _ in value.len..width {
        out.push(u8(0))
    }
}

fun put_octal(out: *string, value, width: int) -> void or string {
    if value < 0 {
        return fail "tar: negative metadata is unsupported"
    }
    remaining := value
    digits: string
    for _ in 0..width - 1 {
        digits.push(u8(int('0') + remaining % 8))
        remaining /= 8
    }
    if remaining != 0 {
        return fail "tar: metadata exceeds octal field"
    }
    for i in 0..digits.len {
        out.push(digits[digits.len - i - 1])
    }
    out.push(u8(0))
    return ok
}

// Deterministic USTAR. Metadata is numeric, uname/gname are empty; mode 0 is
// written as supplied. No compression, PAX or hidden extra records are emitted.
pub fun write(files: &list[File], limits: Limits = default_limits()) -> string or string {
    if !valid_limits(limits) {
        return fail "tar: invalid limits"
    }
    out: string
    entries: list[Entry]
    total := 0
    for file in &files {
        name := file.name.clone()
        if file.is_dir && !name.ends("/") {
            name.push("/")
        }
        if (!file.is_dir && name.ends("/")) || (file.is_dir && file.data.len != 0) {
            return fail "tar: entry kind disagrees with its name or data"
        }
        check_entry(&entries, &name, file.is_dir, file.data.len, total, limits)?
        prefix: string
        tail := name.clone()
        if tail.len > 100 {
            split := -1
            for i in 0..name.len - 1 {
                if name[i] == '/' && i > 0 && i <= 155 && name.len - i - 1 <= 100 {
                    split = i
                }
            }
            if split < 0 {
                return fail "tar: name cannot be represented by USTAR prefix/name fields"
            }
            prefix = name[0..split].clone()
            tail = name[split + 1..].clone()
        }
        padded := ((file.data.len + 511) / 512) * 512
        if out.len > limits.archive_bytes - 1024 || padded > limits.archive_bytes - 1024 - out.len - 512 {
            return fail "tar: output archive limit exceeded"
        }
        header: string
        put_field(*header, &tail, 100)
        put_octal(*header, file.mode, 8)?
        put_octal(*header, file.uid, 8)?
        put_octal(*header, file.gid, 8)?
        put_octal(*header, file.data.len, 12)?
        put_octal(*header, file.mtime, 12)?
        header.push("        ")
        header.push(file.is_dir ? '5' : '0')
        put_field(*header, "", 100)
        header.push("ustar\x0000")
        put_field(*header, "", 64)
        put_octal(*header, 0, 8)?
        put_octal(*header, 0, 8)?
        put_field(*header, &prefix, 155)
        put_field(*header, "", 12)
        sum := 0
        for i in 0..header.len {
            sum += int(header[i])
        }
        out.push(header[0..148])
        put_octal(*out, sum, 7)?
        out.push(" ")
        out.push(header[156..])
        out.push(file.data)
        for _ in file.data.len..padded {
            out.push(u8(0))
        }
        total += file.data.len
        entries.push({name: name, kind: file.is_dir ? Kind.Directory : Kind.File})
    }
    for _ in 0..1024 {
        out.push(u8(0))
    }
    return ok out
}
