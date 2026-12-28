// std:db — типизированные таблицы. Имена и типы колонок берутся из структуры строки.
package db

import (
    "std:binary"
    "std:os"
    "std:strings"
    "std:sort"
    "std:math"
)

const magic = "KONTURDB1\r\n"
const max_frame = 67108864
const max_row = 16777216
const header_size = 24
// Бюджет на служебные поля записи кэша, помимо длины тела.
const cache_overhead = 64

// Одно поле сохраняет формат std:binary — длина и исходные байты файла.
pub struct Blob {
    pub bytes: string
}

pub fun blob(bytes: string) -> Blob = Blob{bytes: bytes}

// Ограничиваем чтение заранее. Полный размер строки проверяется при записи в таблицу.
pub fun read_file(path: &string) -> Blob or string {
    return ok blob(os.read_file(path, limit: max_row)?)
}

pub fun save(value: &Blob, path: &string, replace_existing: bool = true) -> void or string {
    return os.write_atomic(path, value.bytes, replace_existing: replace_existing)
}

enum Kind {
    Integer,
    Text,
    Boolean,
    Real,
    Blob
}

struct KeySpec {
    column: int
    unique: bool
}

struct Index {
    column: int
    unique: bool
    ordered: bool
    tree: Tree
    groups: map[string, list[int]]
}

struct Change {
    slot: int
    which: int
    id: int
    old: Cell
    next: Cell
    had: bool
    added: bool
}

struct Catalog {
    name: string
    schema: string
    keys: list[KeySpec]
}

struct Column[T, V] {
    slot: int
    op: int
    yes: int
    no: int
}

struct Cell {
    n: int
    x: f64
    text: string
}

struct Condition {
    slot: int
    op: int
    value: Cell
    yes: int
    no: int
}

pub struct Query[T] {
    table: Table[T]
    filters: list[Condition]
    order: int
    descending: bool
    skip: int
    take: int
}

pub struct Projection[T, V] {
    query: Query[T]
    column: int
    distinct_values: bool
}

pub struct Grouping[T, V] {
    query: Query[T]
    column: int
}

pub struct Group[V] {
    pub key: V
    pub count: int
}

struct Location {
    offset: int
    size: i32
    fields: i32
    check: u32
    cached: i32
}

struct Page {
    id: int
    bytes: string
    slot: i32
}

struct Fill {
    id: int
    offset: int
    bytes: string
}

struct Fills {
    items: list[Fill]
    bytes: int
    editing: bool
}

// A version lives only while an optimistic edit watches its key.
struct Watch {
    version: int
    users: int
}

struct Relation {
    name: string
    schema: string
    kinds: list[Kind]
    id_column: int
    bound: bool
    changed: bool
    keys: list[KeySpec]
    indexes: list[Index]
    rows: map[int, Location]
    data: map[int, string]
    pending: map[int, string]
    watches: map[int, Watch]
}

struct Store {
    tables: list[Relation]
    file: os.File
    memory: bool
    durable: bool
    cache_limit: int
    cache_used: int
    cache_hits: atomic[int]
    cache_misses: atomic[int]
    track_reads: bool
    active_readers: atomic[int]
    peak_readers: atomic[int]
    pages: list[Page]
    touched: list[atomic[u64]]
    recent_misses: list[atomic[int]]
    free_pages: list[int]
    clock: int
    end: int
    commits: int
    broken: bool
    incomplete: bool
    dirty_bytes: int
    undo: list[Change]
    undo_bytes: int
    crc: u32[256]
}

struct Session {
    store: Store
    active: bool
    tx: bool
    failed: bool
}

pub struct Table[T] {
    link: mutex[Session]
    slot: int
    ready: bool
}

pub struct TableInfo {
    pub name: string
    pub columns: string
    pub rows: int
    pub indexes: int
}

pub struct Info {
    pub tables: list[TableInfo]
    pub commits: int
    pub file_bytes: int
    pub memory: bool
    pub cache_rows: int
    pub cache_hits: int
    pub cache_misses: int
    pub cache_bytes: int
    pub cache_limit: int
    pub durable: bool
    pub peak_readers: int
}

// Эти три адаптера специализируются при проверке схемы.
fun attach[S](game: *S, link: &mutex[Session], setup: bool) -> void or string {
    return fail "db: invalid schema"
}

fun source[S](game: &S) -> mutex[Session] or string {
    return fail "db: invalid schema"
}

fun row_id[T](row: &T) -> int = 0

fun check_access[T](table: &Table[T]) -> void or string {
    if !table.ready {
        return fail "db: unbound table"
    }
    if table.link.held_by_me() {
        return fail "db: recursive access, use tx inside a transaction and keep update callbacks local"
    }
    return ok
}

fun check_table[T](table: &Table[T], session: &Session, name: &string) -> void or string {
    if !table.link.held_by_me() || table.slot < 0 || table.slot >= session.store.tables.len || session.store.tables[table.slot].name != name {
        return fail "db: table belongs to another session or has a different name"
    }
    return ok
}

fun bind_table[T](table: *Table[T], link: &mutex[Session], name, schema: &string, setup: bool) -> void or string {
    slot := -1
    lock session := *link {
        for i, rel in &session.store.tables {
            if rel.name == name {
                slot = i
                break
            }
        }
        if slot == -1 {
            if !setup {
                return fail "db: missing table"
            }
            slot = session.store.tables.len
            if slot >= 4096 {
                return fail "db: too many tables"
            }
            session.store.tables.push(Relation{name: name.clone()})
        }
        if !setup && session.store.tables[slot].schema != schema {
            return fail "db: transaction schema mismatch"
        }
        if setup {
            configure(*session.store.tables[slot], schema)?
            session.store.tables[slot].bound = true
        }
    }
    table = Table[T]{link: link.clone(), slot: slot, ready: true}
    return ok
}

pub enum Storage {
    Disk,
    Memory
}

pub struct Admin {
    pub enabled: bool
    pub port: int
    pub key_file: string
}

pub struct Config {
    pub storage: Storage
    pub path: string
    pub cache_mb: int
    pub track_reads: bool
    pub durable: bool
    pub create: bool
    pub admin: Admin
}

pub fun open[S](path: &string, cache_mb: int = 16, durable: bool = true, create: bool = true) -> S or string {
    return open(Config{path: path.clone(), cache_mb: cache_mb, durable: durable, create: create})
}

pub fun open_config[S](path: &string) -> S or string {
    config := read_config(path)?
    return open(&config)
}

pub fun open[S](config: &Config) -> S or string {
    cache_mb := config.cache_mb
    if cache_mb < 0 || cache_mb > 1048576 {
        return fail "db: invalid cache budget"
    }
    memory := config.storage == Storage.Memory
    if memory && (config.path.len != 0 || config.durable || config.create || cache_mb != 0) {
        return fail "db: memory storage cannot use a disk path, durability or a separate cache"
    }
    store := Store{memory: memory, durable: config.durable, cache_limit: cache_mb * 1048576, cache_hits: atomic[int](0), cache_misses: atomic[int](0)}
    if config.track_reads {
        store.track_reads = true
        store.active_readers = atomic[int](0)
        store.peak_readers = atomic[int](0)
    }
    if !store.memory {
        if config.path.len == 0 {
            return fail "db: missing path"
        }
        load(*store, config.path, config.create, false)?
    }
    link := mutex[Session]({store: store, active: true})
    game: S
    attach(*game, &link, true)?
    lock session := *link {
        for rel in &session.store.tables {
            if !rel.bound {
                return fail "db: missing table in schema: {rel.name}"
            }
        }
        rebuild(*session.store)?
        if session.store.incomplete {
            end := session.store.end
            durable_file := session.store.durable
            os.resize(*session.store.file, end)?
            os.flush(*session.store.file, durable_file)?
            session.store.incomplete = false
        }
        commit(*session.store)?
    }
    return ok game
}

pub fun close[S](game: &S) -> void or string {
    link := source(game)?
    lock session := *link {
        if session.tx {
            return fail "db: cannot close a transaction"
        }
        session.active = false
        store := session.store.take()
        return os.close(*store.file)
    }
}

fun table_size(rel: &Relation) -> int {
    count := rel.rows.len > 0 ? rel.rows.len : rel.data.len
    for id, value in &rel.pending {
        if rel.rows.has(id) || rel.data.has(id) {
            if value.len == 0 {
                count -= 1
            }
        } else if value.len != 0 {
            count += 1
        }
    }
    return count
}

fun describe(store: &Store) -> Info {
    info := Info{
        commits: store.commits,
        file_bytes: store.end,
        memory: store.memory,
        cache_rows: store.pages.len - store.free_pages.len,
        cache_hits: store.cache_hits.load(),
        cache_misses: store.cache_misses.load(),
        cache_bytes: store.cache_used,
        cache_limit: store.cache_limit,
        durable: store.durable
    }
    if store.track_reads {
        info.peak_readers = store.peak_readers.load()
    }
    for rel in &store.tables {
        info.tables.push(TableInfo{name: rel.name.clone(), columns: rel.schema.clone(), rows: table_size(rel), indexes: rel.keys.len})
    }
    return info
}

pub fun info[S](game: &S) -> Info or string {
    link := source(game)?
    lock session := &link {
        if !session.active {
            return fail "db: closed"
        }
        return ok describe(session.store)
    }
}

fun begin_read(store: &Store) {
    if store.track_reads {
        n := store.active_readers.add(1)
        for {
            peak := store.peak_readers.load()
            if peak >= n || store.peak_readers.compare_swap(peak, n) {
                return
            }
        }
    }
}

fun end_read(store: &Store) {
    if store.track_reads {
        store.active_readers.add(-1)
    }
}

fun exists(rel: &Relation, id: int) -> bool {
    if value := &rel.pending.get(id) {
        return value.len != 0
    }
    return rel.rows.has(id) || rel.data.has(id)
}

// Readers only set bits. The CLOCK hand clears them under the write lock.
fun touch(store: &Store, at: int) {
    i := at / 64
    mask := u64(1) << (at & 63)
    for {
        bits := store.touched[i].load()
        if (bits & mask) != 0 || store.touched[i].compare_swap(bits, bits | mask) {
            return
        }
    }
}

fun clear_touch(store: &Store, at: int) -> bool {
    i := at / 64
    mask := u64(1) << (at & 63)
    bits := store.touched[i].load()
    if (bits & mask) == 0 {
        return false
    }
    store.touched[i].store(bits ^ mask)
    return true
}

// Under cache pressure an isolated miss should not take the exclusive
// lock to evict a resident row. Remember only an offset, never row data.
// Offset reuse is impossible in an open append-only session. Collisions
// affect admission only, not the value read or the publication checks.
fun admit(store: &Store, offset: int) -> bool {
    if store.recent_misses.len == 0 || store.cache_used < store.cache_limit - store.cache_limit / 8 {
        return true
    }
    at := (offset ^ (offset >> 12)) % store.recent_misses.len
    if store.recent_misses[at].load() == offset {
        return true
    }
    store.recent_misses[at].store(offset)
    return false
}

// One result may cover millions of rows. Bound the extra memory for staging
// cold reads. A single large row still fits if the configured cache allows it.
fun want_fill(store: &Store, fills: &Fills, offset, size: int) -> bool {
    cost := cache_overhead + size
    if fills.editing || cost > store.cache_limit - fills.bytes || (fills.bytes > 0 && cost > 1048576 - fills.bytes) {
        return false
    }
    return admit(store, offset)
}

fun stage_fill(fills: *Fills, id, offset: int, bytes: string) {
    fills.bytes += cache_overhead + bytes.len
    fills.items.push(Fill{id: id, offset: offset, bytes: bytes})
}

// A writer may have won the race after our read. Offsets in this append-only
// file identify row versions. Never publish a stale or already cached version.
fun publish[T](table: &Table[T], fills: *Fills) {
    if fills.items.len == 0 {
        return
    }
    slot := table.slot
    lock session := *table.link {
        if !session.active {
            return
        }
        for item in *fills.items {
            if loc := session.store.tables[slot].rows.get(item.id) {
                if loc.offset == item.offset && loc.cached == 0 && !session.store.tables[slot].pending.has(item.id) {
                    cache(*session.store, slot, item.id, item.bytes.take())
                }
            }
        }
    }
}

fun read_value[T](store: &Store, slot, id: int, row: *T, fills: *Fills) -> void or string {
    if value := &store.tables[slot].pending.get(id) {
        if value.len == 0 {
            return fail "db: not found"
        }
        return binary.decode(value, *row, max_alloc: max_frame)
    }
    if !store.memory {
        if loc := store.tables[slot].rows.get(id) {
            if loc.cached == 0 {
                store.cache_misses.add(1)
                value := cold(store, slot, loc)?
                binary.decode(value, *row, max_alloc: max_frame)?
                if want_fill(store, fills, loc.offset, value.len) {
                    stage_fill(*fills, id, loc.offset, value)
                }
                return ok
            }
            store.cache_hits.add(1)
            at := int(loc.cached) - 1
            touch(store, at)
            return binary.decode(store.pages[at].bytes, *row, max_alloc: max_frame)
        }
    }
    if value := &store.tables[slot].data.get(id) {
        return binary.decode(value, *row, max_alloc: max_frame)
    }
    return fail "db: not found"
}

fun read_for_edit[T](store: &Store, slot, id: int, row: *T) -> void or string {
    fills := Fills{editing: true}
    return read_value(store, slot, id, *row, *fills)
}

fun changed(rel: *Relation, id: int) {
    if rel.watches.len > 0 && rel.watches.has(id) {
        rel.watches[id].version += 1
    }
}

fun put(session: *Session, slot, id: int, value: string) -> void or string {
    if session.store.broken {
        return fail "db: reopen after a failed write"
    }
    if value.len > max_row {
        return fail "db: row exceeds 16 MiB"
    }
    if !session.tx && session.store.memory {
        update_keys(*session.store, slot, id, &value, false)?
        changed(*session.store.tables[slot], id)
        if value.len == 0 {
            session.store.tables[slot].data.remove(id)
        } else {
            session.store.tables[slot].data[id] = value
        }
        session.store.commits += 1
        return ok
    }
    extra := value.len + 17
    if previous := &session.store.tables[slot].pending.get(id) {
        extra -= previous.len + 17
    }
    if session.store.dirty_bytes + extra > max_frame {
        return fail "db: transaction exceeds 64 MiB"
    }
    update_keys(*session.store, slot, id, &value, true)?
    session.store.dirty_bytes += extra
    session.store.tables[slot].pending[id] = value
    if !session.tx {
        commit(*session.store)?
    }
    return ok
}

pub fun insert[T](table: &Table[T], row: &T) -> void or string {
    check_access(table)?
    key := row_id(row)
    value := binary.encode(row)
    lock session := *table.link {
        if !session.active {
            return fail "db: closed"
        }
        if exists(session.store.tables[table.slot], key) {
            return fail "db: duplicate id"
        }
        return put(*session, table.slot, key, value)
    }
}

pub fun get[T](table: &Table[T], id: int) -> T or string {
    check_access(table)?
    row: T
    fills: Fills
    defer {
        publish(table, *fills)
    }
    lock session := &table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        read_value(session.store, table.slot, id, *row, *fills)?
    }
    return ok row
}

pub fun count[T](table: &Table[T]) -> int or string {
    check_access(table)?
    lock session := &table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        return ok table_size(session.store.tables[table.slot])
    }
}

fun save_edit[T](session: *Session, slot, id: int, row: &T) -> void or string {
    if row_id(row) != id {
        return fail "db: cannot change id"
    }
    return put(*session, slot, id, binary.encode(row))
}

pub fun update[T](table: &Table[T], id: int, edit: fun(*T)) -> void or string {
    check_access(table)?
    lock session := *table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        row: T
        read_for_edit(session.store, table.slot, id, *row)?
        edit(*row)
        return save_edit(*session, table.slot, id, &row)
    }
}

// Validate and return the saved version under one write lock. The row is
// private until save_edit succeeds. In a transaction it is still provisional.
pub fun update_returning[T](table: &Table[T], id: int, edit: fun(*T) -> void or string) -> T or string {
    check_access(table)?
    lock session := *table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        row: T
        read_for_edit(session.store, table.slot, id, *row)?
        edit(*row)?
        save_edit(*session, table.slot, id, &row)?
        return ok row
    }
}

// The callback runs once, outside the database lock. An intervening commit
// on this key, even delete-and-reinsert of identical bytes, returns false.
pub fun try_update[T](table: &Table[T], id: int, edit: fun(*T)) -> bool or string {
    check_access(table)?
    slot := table.slot
    version := 0
    row: T
    lock session := *table.link {
        if !session.active || session.failed || session.tx {
            return fail "db: optimistic edits require an active database outside a transaction"
        }
        read_for_edit(session.store, slot, id, *row)?
        watch := session.store.tables[slot].watches.get(id) or Watch{}
        version = watch.version
        watch.users += 1
        session.store.tables[slot].watches[id] = watch
    }
    edit(*row)
    bytes := binary.encode(row)
    lock session := *table.link {
        if !session.active {
            return fail "db: closed"
        }
        watch := session.store.tables[slot].watches[id]
        watch.users -= 1
        if watch.users == 0 {
            session.store.tables[slot].watches.remove(id)
        } else {
            session.store.tables[slot].watches[id] = watch
        }
        if row_id(&row) != id {
            return fail "db: cannot change id"
        }
        if watch.version != version {
            return ok false
        }
        put(*session, slot, id, bytes)?
        return ok true
    }
}

pub fun delete[T](table: &Table[T], id: int) -> void or string {
    check_access(table)?
    lock session := *table.link {
        if !session.active {
            return fail "db: closed"
        }
        if !exists(session.store.tables[table.slot], id) {
            return fail "db: not found"
        }
        return put(*session, table.slot, id, "")
    }
}

pub fun transaction[S](game: &S, body: fun(&S) -> void or string) -> void or string {
    link := source(game)?
    lock parent := *link {
        if !parent.active || parent.tx {
            return fail "db: closed or nested transaction"
        }
        child := mutex[Session]({store: parent.store.take(), active: true, tx: true})
        tx: S
        switch failure in attach(*tx, &child, false) {
        case fail:
            lock done := *child {
                done.active = false
                parent.store = done.store.take()
            }
            return fail failure
        case ok:
        }
        result := body(&tx)
        aborted := false
        lock done := *child {
            done.active = false
            aborted = done.failed
            parent.store = done.store.take()
        }
        switch reason in result {
        case fail:
            discard(*parent.store)
            return fail reason
        case ok:
            if aborted {
                discard(*parent.store)
                return fail "db: transaction aborted by a failed batch"
            }
            return commit(*parent.store)
        }
    }
}

// Explicit mutable context keeps updates visible without writable captures.
pub fun transaction_with[S, C](game: &S, context: *C, body: fun(&S, *C) -> void or string) -> void or string {
    link := source(game)?
    lock parent := *link {
        if !parent.active || parent.tx {
            return fail "db: closed or nested transaction"
        }
        child := mutex[Session]({store: parent.store.take(), active: true, tx: true})
        tx: S
        switch failure in attach(*tx, &child, false) {
        case fail:
            lock done := *child {
                done.active = false
                parent.store = done.store.take()
            }
            return fail failure
        case ok:
        }
        result := body(&tx, *context)
        aborted := false
        lock done := *child {
            done.active = false
            aborted = done.failed
            parent.store = done.store.take()
        }
        switch reason in result {
        case fail:
            discard(*parent.store)
            return fail reason
        case ok:
            if aborted {
                discard(*parent.store)
                return fail "db: transaction aborted by a failed batch"
            }
            return commit(*parent.store)
        }
    }
}

fun valid_name(name: &string) -> bool {
    if name.len == 0 || name.len > 1024 || !strings.valid_utf8(name) {
        return false
    }
    for i in 0..name.len {
        byte := name[i]
        if byte < 128 && byte != 95 && (byte < 65 || byte > 90) && (byte < 97 || byte > 122) && (i == 0 || byte < 48 || byte > 57) {
            return false
        }
    }
    return true
}

// Индекс столбца совпадает с его позицией в двоичной записи. Старые позиции стабильны.
fun configure(rel: *Relation, schema: &string) -> void or string {
    if schema == rel.schema && rel.kinds.len != 0 {
        return ok
    }
    if rel.schema.len > 0 && (!strings.starts(schema, rel.schema) || schema.len <= rel.schema.len || schema[rel.schema.len] != 44) {
        return fail "db: incompatible schema for {rel.name}, explicit migration required"
    }
    if !valid_name(rel.name) || schema.len == 0 || schema.len > 131072 || !strings.valid_utf8(schema) {
        return fail "db: invalid catalog"
    }
    seen: map[string, bool]
    id := -1
    kinds: list[Kind]
    for column in &strings.split(schema, ",") {
        parts := strings.split(column, ":")
        if parts.len != 2 || !valid_name(parts[0]) || seen.has(parts[0]) || kinds.len >= 1024 {
            return fail "db: invalid column"
        }
        seen[parts[0].clone()] = true
        if parts[0] == "id" && parts[1] == "int" {
            id = kinds.len
        }
        switch parts[1] {
        case "int":
            kinds.push(Kind.Integer)
        case "bool":
            kinds.push(Kind.Boolean)
        case "string":
            kinds.push(Kind.Text)
        case "blob":
            kinds.push(Kind.Blob)
        case "f64":
            kinds.push(Kind.Real)
        default:
            return fail "db: invalid column type"
        }
    }
    if id < 0 {
        return fail "db: missing primary key"
    }
    // При добавлении колонок старое тело получает нулевые значения. Проверяем
    // итоговый размер до записи схемы, пока исходная база полностью читаема.
    if rel.rows.len != 0 {
        widths: list[int]
        widths.push(0)
        width := 0
        for kind in &kinds {
            width += kind == Kind.Real ? 8 : 1
            widths.push(width)
        }
        for _, loc in &rel.rows {
            if int(loc.size) + width - widths[int(loc.fields)] > max_row {
                return fail "db: migration would exceed 16 MiB per row"
            }
        }
    }
    rel.id_column = id
    rel.schema = schema.clone()
    rel.kinds = kinds
    rel.changed = true
    return ok
}

fun build_crc(store: *Store) {
    for i in 0..256 {
        x := u32(i)
        for bit in 0..8 {
            x = (x & 1) == 0 ? x >> 1 : 0xedb88320 ^ (x >> 1)
        }
        store.crc[i] = x
    }
}

fun checksum(store: &Store, bytes: &string) -> u32 = crc_bytes(store.crc, bytes)

fun crc_bytes(table: &u32[256], bytes: &string) -> u32 {
    c: u32 = 0xffffffff
    for i in 0..bytes.len {
        c = table[int((c ^ u32(bytes[i])) & 255)] ^ (c >> 8)
    }
    return c ^ 0xffffffff
}

// Канонический unsigned LEB128, тот же порядок байтов, что и в std:binary.
fun varint(bytes: &string, pos: *int) -> u64 or string {
    bits: u64
    for shift in 0..10 {
        if pos >= bytes.len {
            return fail "db: truncated integer"
        }
        b := bytes[pos]
        pos += 1
        if shift == 9 && b > 1 {
            return fail "db: integer out of range"
        }
        bits |= u64(b & 127) << u64(shift * 7)
        if b < 128 {
            if shift > 0 && b == 0 {
                return fail "db: noncanonical integer"
            }
            return ok bits
        }
    }
    return fail "db: malformed integer"
}

fun byte_count(bytes: &string, pos: *int, kind: Kind) -> int or string {
    size := varint(bytes, *pos)?
    if size > u64(bytes.len - pos) {
        return fail kind == Kind.Blob ? "db: truncated blob" : "db: truncated string"
    }
    return ok int(size)
}

fun skip(bytes: &string, pos: *int, kind: Kind) -> void or string {
    switch kind {
    case Kind.Integer:
        _ = varint(bytes, *pos)?
    case Kind.Boolean:
        if pos >= bytes.len || bytes[pos] > 1 {
            return fail "db: malformed boolean"
        }
        pos += 1
    case Kind.Real:
        if bytes.len - pos < 8 {
            return fail "db: malformed float"
        }
        pos += 8
    case Kind.Text, Kind.Blob:
        size := byte_count(bytes, *pos, kind)?
        pos += size
    }
    return ok
}

fun validate(rel: &Relation, id: int, bytes: &string) -> void or string {
    pos := 0
    for i, kind in &rel.kinds {
        if i == rel.id_column {
            bits := varint(bytes, *pos)?
            if (int(bits >> 1) ^ -int(bits & 1)) != id {
                return fail "db: incorrect primary key"
            }
        } else {
            skip(bytes, *pos, kind)?
        }
    }
    if pos != bytes.len {
        return fail "db: trailing row data"
    }
    return ok
}

fun replay_catalog(store: *Store, slot: int, bytes: &string) -> void or string {
    catalog: Catalog
    binary.decode(bytes, *catalog, max_alloc: 262144)?
    if slot > store.tables.len || slot >= 4096 {
        return fail "db: invalid table number"
    }
    if slot == store.tables.len {
        for rel in &store.tables {
            if rel.name == catalog.name {
                return fail "db: duplicate table name"
            }
        }
        store.tables.push(Relation{name: catalog.name.clone()})
    }
    if store.tables[slot].name != catalog.name {
        return fail "db: table name changed"
    }
    configure(*store.tables[slot], catalog.schema)?
    if catalog.keys.len > store.tables[slot].kinds.len || catalog.keys.len < store.tables[slot].keys.len {
        return fail "db: bad index catalog"
    }
    seen: map[int, bool]
    for i, key in &catalog.keys {
        if key.column < 0 || key.column >= store.tables[slot].kinds.len || seen.has(key.column) {
            return fail "db: invalid index"
        }
        if i < store.tables[slot].keys.len && (key.column != store.tables[slot].keys[i].column || key.unique != store.tables[slot].keys[i].unique) {
            return fail "db: index definition changed"
        }
        seen[key.column] = true
    }
    store.tables[slot].changed = false
    store.tables[slot].keys = catalog.keys.take()
    return ok
}

fun replay(store: *Store, payload: &string, base: int) -> void or string {
    at := 0
    for at < payload.len {
        tag := payload[at]
        slot := int(binary.read_u32_le(payload, at + 1)?)
        size := int(binary.read_u32_le(payload, at + 5)?)
        at += 9
        if tag == 1 {
            if size > payload.len - at || size > 524288 {
                return fail "db: bad catalog size"
            }
            unsafe {
                replay_catalog(*store, slot, payload[at..at + size])?
            }
        } else if tag == 2 {
            if slot >= store.tables.len {
                return fail "db: unknown table"
            }
            id := (binary.read_u64_le(payload, at)?) as int
            at += 8
            if size > max_row || size > payload.len - at {
                return fail "db: invalid row size"
            }
            if size == 0 {
                store.tables[slot].rows.remove(id)
            } else {
                crc: u32
                unsafe {
                    validate(store.tables[slot], id, payload[at..at + size])?
                    crc = checksum(store, payload[at..at + size])
                }
                store.tables[slot].rows[id] = Location{offset: base + at, size: i32(size), fields: i32(store.tables[slot].kinds.len), check: crc}
            }
        } else {
            return fail "db: unknown log record"
        }
        at += size
    }
    return ok
}

fun load(store: *Store, path: &string, create, readonly: bool) -> void or string {
    if create && !readonly && !os.exists(path) {
        os.write_atomic(path, magic, durable: store.durable, replace_existing: false)?
    }
    store.file = os.open(path, readonly ? os.Mode.Read : os.Mode.ReadWrite)?
    os.lock_file(*store.file, exclusive: !readonly)?
    build_crc(*store)
    length := os.seek(*store.file, 0, os.Seek.End)?
    _ = os.seek(*store.file, 0)?
    if os.read(*store.file, magic.len)? != magic {
        return fail "db: unknown file format"
    }
    store.end = magic.len
    for store.end < length {
        if length - store.end < header_size {
            break
        }
        header := os.read(*store.file, header_size)?
        if binary.read_u32_le(&header, 0)? != 0x3142444b {
            return fail "db: corrupt frame signature"
        }
        size := binary.read_u32_le(&header, 4)?
        inverse := binary.read_u32_le(&header, 8)?
        crc := binary.read_u32_le(&header, 12)?
        sequence := binary.read_u64_le(&header, 16)?
        if size == 0 || size > max_frame || (size ^ inverse) != 0xffffffff || sequence != u64(store.commits + 1) {
            return fail "db: corrupt frame header"
        }
        if int(size) > length - store.end - header_size {
            break
        }
        payload := os.read(*store.file, int(size))?
        if payload.len != int(size) || checksum(store, &payload) != crc {
            return fail "db: checksum mismatch"
        }
        replay(*store, &payload, store.end + header_size)?
        store.end += header_size + payload.len
        store.commits += 1
    }
    if store.end != length {
        if readonly {
            return fail "db: incomplete final transaction"
        }
        store.incomplete = true
    }
    return ok
}

// Восстановление индексов начинается только после проверки всех схем.
fun rebuild(store: *Store) -> void or string {
    for slot in 0..store.tables.len {
        for i in 0..store.tables[slot].keys.len {
            spec := store.tables[slot].keys[i]
            idx := build_index(*store, slot, spec)?
            store.tables[slot].indexes.push(idx)
        }
    }
    return ok
}

pub fun inspect(path: &string) -> Info or string {
    store := Store{cache_hits: atomic[int](0), cache_misses: atomic[int](0)}
    load(*store, path, false, true)?
    rebuild(*store)?
    return ok describe(&store)
}

fun flag(text: &string) -> bool or string {
    if text != "true" && text != "false" {
        return fail "db: expected true or false"
    }
    return ok text == "true"
}

fun relative_path(config_file, path: &string) -> string {
    if path.len == 0 || path[0] == 47 || path[0] == 92 || (path.len >= 2 && path[1] == 58) {
        return path.clone()
    }
    return os.path_join(os.path_dir(config_file), path)
}

pub fun read_config(path: &string) -> Config or string {
    input := os.read_file(path, limit: 65536)?
    if !strings.valid_utf8(&input) {
        return fail "db: config is not UTF-8"
    }
    config := Config{admin: Admin{port: 9001}}
    seen: map[string, bool]
    for line in &strings.lines(&input) {
        text := &strings.trim(line)
        if text.len == 0 || text[0] == 35 {
            continue
        }
        pos := strings.index(text, "=") or -1
        if pos < 1 {
            return fail "db: expected key = value"
        }
        key := strings.trim(text[..pos]).clone()
        value := &strings.trim(text[pos + 1..])
        if value.len == 0 || seen.has(key) {
            return fail "db: missing value or duplicate option"
        }
        seen[key.clone()] = true
        switch key {
        case "storage":
            if value != "memory" && value != "disk" {
                return fail "db: storage must be disk or memory"
            }
            config.storage = value == "memory" ? Storage.Memory : Storage.Disk
        case "path":
            config.path = relative_path(path, value)
        case "cache_mb":
            config.cache_mb = strings.parse_int(value)?
        case "track_reads":
            config.track_reads = flag(value)?
        case "durable":
            config.durable = flag(value)?
        case "create":
            config.create = flag(value)?
        case "admin.enabled":
            config.admin.enabled = flag(value)?
        case "admin.key_file":
            config.admin.key_file = relative_path(path, value)
        case "admin.port":
            config.admin.port = strings.parse_int(value)?
        default:
            return fail "db: unknown config option"
        }
    }
    if !seen.has("storage") {
        return fail "db: specify storage = disk or storage = memory"
    }
    if config.storage == Storage.Disk {
        if config.path.len == 0 {
            return fail "db: disk storage requires path"
        }
        if !seen.has("cache_mb") {
            config.cache_mb = 16
        }
        if !seen.has("durable") {
            config.durable = true
        }
        if !seen.has("create") {
            config.create = true
        }
    } else if seen.has("path") || seen.has("durable") || seen.has("cache_mb") || seen.has("create") {
        return fail "db: disk options in a memory config"
    }
    if config.cache_mb < 0 || config.cache_mb > 1048576 || config.admin.port < 1 || config.admin.port > 65535 {
        return fail "db: invalid cache size or admin port"
    }
    if config.admin.enabled && config.admin.key_file.len == 0 {
        return fail "db: admin.key_file is required"
    }
    return ok config
}

fun cold(store: &Store, slot: int, loc: Location) -> string or string = read_record(store.file, store.crc, store.tables[slot], loc)

fun read_record(file: &os.File, crc: &u32[256], rel: &Relation, loc: Location) -> string or string {
    bytes := os.read_at(file, loc.offset, int(loc.size))?
    if bytes.len != int(loc.size) || crc_bytes(crc, &bytes) != loc.check {
        return fail "db: row checksum mismatch"
    }
    for i in int(loc.fields)..rel.kinds.len {
        if rel.kinds[i] == Kind.Real {
            binary.write_u64_le(*bytes, 0)
        } else {
            bytes.push(u8(0))
        }
    }
    return ok bytes
}

fun evict(store: *Store, at: int) {
    _ = clear_touch(store, at)
    page := store.pages[at].take()
    store.cache_used -= page.bytes.len + cache_overhead
    store.tables[int(page.slot)].rows[page.id].cached = 0
    store.free_pages.push(at)
}

// CLOCK — второй шанс для недавно читавшихся строк. Вытеснение никогда не пишет на диск.
fun cache(store: *Store, slot, id: int, bytes: string) {
    if bytes.len == 0 || bytes.len + cache_overhead > store.cache_limit {
        return
    }
    if store.recent_misses.len == 0 && store.cache_used + bytes.len + cache_overhead > store.cache_limit {
        slots := store.cache_limit / 1024
        if slots > 4096 {
            slots = 4096
        }
        store.recent_misses.reserve(slots)
        for i in 0..slots {
            store.recent_misses.push(atomic[int](0))
        }
    }
    for store.cache_used + bytes.len + cache_overhead > store.cache_limit {
        at := store.clock
        store.clock = at + 1 == store.pages.len ? 0 : at + 1
        if store.pages[at].bytes.len == 0 {
            continue
        }
        if !clear_touch(store, at) {
            evict(*store, at)
        }
    }
    store.cache_used += bytes.len + cache_overhead
    page := Page{slot: i32(slot), id: id, bytes: bytes}
    at := store.free_pages.pop() or store.pages.len
    if at == store.pages.len {
        if at % 64 == 0 {
            store.touched.push(atomic[u64](0))
        }
        store.pages.push(page)
    } else {
        store.pages[at] = page
    }
    store.tables[slot].rows[id].cached = i32(at + 1)
}

fun discard(store: *Store) {
    for store.undo.len > 0 {
        last := store.undo.len - 1
        change := store.undo[last].take()
        store.undo.remove(last)
        reverse_change(*store.tables[change.slot].indexes[change.which], &change)
    }
    for rel in *store.tables {
        rel.pending.clear()
    }
    store.dirty_bytes = 0
    store.undo_bytes = 0
}

fun write_frame(file: *os.File, crc: &u32[256], payload: &string, sequence: int) -> void or string {
    if payload.len == 0 || payload.len > max_frame {
        return fail "db: invalid transaction size"
    }
    header: string
    binary.write_u32_le(*header, 0x3142444b)
    binary.write_u32_le(*header, u32(payload.len))
    binary.write_u32_le(*header, u32(payload.len) ^ 0xffffffff)
    binary.write_u32_le(*header, crc_bytes(crc, payload))
    binary.write_u64_le(*header, u64(sequence))
    os.write(*file, &header)?
    os.write(*file, payload)?
    return ok
}

fun append_frame(store: *Store, payload: &string) -> void or string {
    _ = os.seek(*store.file, store.end)?
    write_frame(*store.file, store.crc, payload, store.commits + 1)?
    os.flush(*store.file, store.durable)?
    store.end += header_size + payload.len
    return ok
}

fun encode_catalog(payload: *string, slot: int, rel: &Relation) {
    entry := Catalog{name: rel.name.clone(), schema: rel.schema.clone(), keys: rel.keys.clone()}
    bytes := binary.encode(entry)
    payload.push(u8(1))
    binary.write_u32_le(*payload, u32(slot))
    binary.write_u32_le(*payload, u32(bytes.len))
    payload.push(bytes)
}

fun encode_row(payload: *string, slot, id: int, bytes: &string) {
    payload.push(u8(2))
    binary.write_u32_le(*payload, u32(slot))
    binary.write_u32_le(*payload, u32(bytes.len))
    binary.write_u64_le(*payload, id as u64)
    payload.push(bytes)
}

fun serialize(store: &Store, payload: *string) {
    if store.dirty_bytes > 0 {
        payload.reserve(store.dirty_bytes)
    }
    for slot, rel in &store.tables {
        if rel.changed {
            encode_catalog(*payload, slot, rel)
        }
    }
    for slot, rel in &store.tables {
        for id, bytes in &rel.pending {
            encode_row(*payload, slot, id, bytes)
        }
    }
}

// Снимок создаётся в соседнем временном файле и публикуется целиком.
// Записывается только актуальное состояние. История транзакций начинается заново.
fun flush_snapshot(file: *os.File, crc: &u32[256], payload: *string, seq: *int) -> void or string {
    if payload.len > 0 {
        seq += 1
        write_frame(*file, crc, payload, seq)?
        payload.clear()
    }
    return ok
}

fun write_snapshot(dest: *os.File, src: *os.File, tables: &list[Relation], crc: &u32[256]) -> void or string {
    os.write(*dest, magic)?
    payload: string
    seq := 0
    for slot, rel in &tables {
        encode_catalog(*payload, slot, rel)
        if payload.len >= 1048576 {
            flush_snapshot(*dest, crc, *payload, *seq)?
        }
        for id, value in &rel.data {
            encode_row(*payload, slot, id, value)
            if payload.len >= 1048576 {
                flush_snapshot(*dest, crc, *payload, *seq)?
            }
        }
        for id, loc in &rel.rows {
            value := read_record(src, crc, rel, loc)?
            encode_row(*payload, slot, id, &value)
            if payload.len >= 1048576 {
                flush_snapshot(*dest, crc, *payload, *seq)?
            }
        }
    }
    return flush_snapshot(*dest, crc, *payload, *seq)
}

fun copy_snapshot(link: &mutex[Session], path: &string) -> void or string {
    if os.exists(path) {
        return fail "db: backup destination already exists"
    }
    return os.write_atomic_stream(path, dest -> {
        lock session := *link {
            if !session.active || session.tx || session.store.broken || session.store.tables.len == 0 {
                return fail "db: cannot back up this session"
            }
            if session.store.memory {
                build_crc(*session.store)
            }
            write_snapshot(*dest, *session.store.file, session.store.tables, session.store.crc)?
        }
        }, durable: true, replace_existing: false)
}

pub fun backup[S](game: &S, path: &string) -> void or string {
    link := source(game)?
    return copy_snapshot(&link, path)
}

pub fun compact(path, destination: &string) -> void or string {
    store := Store{cache_hits: atomic[int](0), cache_misses: atomic[int](0)}
    load(*store, path, false, true)?
    rebuild(*store)?
    link := mutex[Session]({store: store, active: true})
    return copy_snapshot(&link, destination)
}

// Каждая группа изменений записана одним кадром. До flush основной индекс неизменен.
fun commit(store: *Store) -> void or string {
    dirty := store.dirty_bytes > 0
    for rel in &store.tables {
        dirty = dirty || rel.changed
    }
    if !dirty {
        return ok
    }
    if store.broken {
        discard(*store)
        return fail "db: reopen after a failed write"
    }
    if !store.memory {
        payload: string
        serialize(store, *payload)
        switch reason in append_frame(*store, &payload) {
        case ok:
        case fail:
            store.broken = true
            discard(*store)
            _ = os.resize(*store.file, store.end)
            _ = os.flush(*store.file, store.durable)
            return fail reason
        }
    }
    // Те же плотные map в неизменном порядке. Каталог расположен перед записями.
    offset := store.end - store.dirty_bytes
    for slot in 0..store.tables.len {
        store.tables[slot].changed = false
        if store.tables[slot].pending.len == 0 {
            continue
        }
        changes := store.tables[slot].pending.take()
        for id, bytes in *changes {
            changed(*store.tables[slot], id)
            if store.memory {
                if bytes.len == 0 {
                    store.tables[slot].data.remove(id)
                } else {
                    store.tables[slot].data[id] = bytes.take()
                }
                continue
            }
            if old := store.tables[slot].rows.get(id) {
                if old.cached > 0 {
                    evict(*store, int(old.cached) - 1)
                }
            }
            offset += 17
            if bytes.len == 0 {
                store.tables[slot].rows.remove(id)
            } else {
                loc := Location{offset: offset, size: i32(bytes.len), fields: i32(store.tables[slot].kinds.len), check: checksum(store, bytes)}
                offset += bytes.len
                store.tables[slot].rows[id] = loc
                cache(*store, slot, id, bytes.take())
            }
        }
        changes.clear()
        store.tables[slot].pending = changes
    }
    store.dirty_bytes = 0
    store.undo.clear()
    store.undo_bytes = 0
    store.commits += 1
    return ok
}

pub fun sync[S](game: &S) -> void or string {
    link := source(game)?
    lock session := *link {
        if !session.active || session.tx || session.store.broken {
            return fail "db: cannot sync an inactive or pending session"
        }
        if !session.store.memory {
            os.flush(*session.store.file, true)?
        }
    }
    return ok
}

fun fetch(store: &Store, slot, id: int, fills: *Fills) -> string or string {
    if value := &store.tables[slot].pending.get(id) {
        if value.len == 0 {
            return fail "db: not found"
        }
        return ok value.clone()
    }
    if !store.memory {
        loc := store.tables[slot].rows.get(id) or Location{}
        if loc.size == 0 {
            return fail "db: not found"
        }
        if loc.cached == 0 {
            store.cache_misses.add(1)
            bytes := cold(store, slot, loc)?
            if want_fill(store, fills, loc.offset, bytes.len) {
                stage_fill(*fills, id, loc.offset, bytes.clone())
            }
            return ok bytes
        }
        store.cache_hits.add(1)
        at := int(loc.cached) - 1
        touch(store, at)
        return ok store.pages[at].bytes.clone()
    }
    if value := &store.tables[slot].data.get(id) {
        return ok value.clone()
    }
    return fail "db: not found"
}

fun cell(value: int) -> Cell = Cell{n: value}

fun cell(value: f64) -> Cell = Cell{x: value}

fun cell(value: bool) -> Cell = Cell{n: value ? 1 : 0}

fun cell(value: &string) -> Cell = Cell{text: value.clone()}

fun cell(value: &Blob) -> Cell = Cell{text: value.bytes.clone()}

fun position(rel: &Relation, bytes: &string, column: int) -> int or string {
    if column < 0 || column >= rel.kinds.len {
        return fail "db: invalid column"
    }
    pos := 0
    for i in 0..column {
        skip(bytes, *pos, rel.kinds[i])?
    }
    return ok pos
}

fun as_number(bits: u64) -> int = int(bits >> 1) ^ -int(bits & 1)

fun read_cell(rel: &Relation, bytes: &string, column: int) -> Cell or string {
    pos := position(rel, bytes, column)?
    switch rel.kinds[column] {
    case Kind.Integer:
        return ok cell(as_number(varint(bytes, *pos)?))
    case Kind.Boolean:
        return ok cell(binary.read_u8(bytes, pos)? != 0)
    case Kind.Real:
        return ok cell(binary.read_f64_le(bytes, pos)?)
    case Kind.Text, Kind.Blob:
        size := byte_count(bytes, *pos, rel.kinds[column])?
        unsafe {
            return ok cell(bytes[pos..pos + size])
        }
    }
}

fun compare(a, b: &Cell) -> int {
    if a.n != b.n {
        return a.n < b.n ? -1 : 1
    }
    if a.x != b.x {
        if math.is_nan(a.x) || math.is_nan(b.x) {
            return math.is_nan(a.x) == math.is_nan(b.x) ? 0 : (math.is_nan(a.x) ? 1 : -1)
        }
        return a.x < b.x ? -1 : 1
    }
    if a.text == b.text {
        return 0
    }
    return a.text < b.text ? -1 : 1
}

fun match_row(rel: &Relation, bytes: &string, filters: &list[Condition]) -> bool or string {
    at := 0
    for at < filters.len {
        filter := &filters[at]
        field := read_cell(rel, bytes, filter.slot)?
        cmp := compare(&field, filter.value)
        matched := (filter.op == 0 && cmp == 0) || (filter.op == 1 && cmp != 0) || (filter.op == 2 && cmp < 0) || (filter.op == 3 && cmp <= 0) || (filter.op == 4 && cmp > 0) || (filter.op == 5 && cmp >= 0)
        jump := matched ? filter.yes : filter.no
        if jump == 0 {
            return ok false
        }
        at += jump
    }
    return ok true
}

fun query[T](table: &Table[T]) -> Query[T] = Query[T]{table: table.clone(), take: -1, order: -1}

pub fun where[T, V](table: &Table[T], field: Column[T, V], value: &V) -> Query[T] {
    return where(query(table), field, value)
}

pub fun where[T, V](q: Query[T], field: Column[T, V], value: &V) -> Query[T] {
    q.filters.push(Condition{slot: field.slot, op: field.op, value: cell(value), yes: 1})
    return q
}

// The compiler checks every leaf's column and value before constructing terms.
pub fun condition[T, V](field: Column[T, V], value: &V) -> Condition {
    return Condition{slot: field.slot, op: field.op, value: cell(value), yes: field.yes, no: field.no}
}

pub fun where_terms[T](table: &Table[T], terms: list[Condition]) -> Query[T] {
    return where_terms(query(table), terms)
}

pub fun where_terms[T](q: Query[T], terms: list[Condition]) -> Query[T] {
    if q.filters.len == 0 {
        q.filters = terms.take()
    } else {
        q.filters.reserve(q.filters.len + terms.len)
        for term in *terms {
            q.filters.push(term.take())
        }
    }
    return q
}

fun simple_filters(filters: &list[Condition]) -> bool {
    for filter in &filters {
        if filter.yes != 1 || filter.no != 0 {
            return false
        }
    }
    return true
}

pub fun order_by_desc[T, V](table: &Table[T], field: Column[T, V]) -> Query[T] {
    return order_by_desc(query(table), field)
}

pub fun order_by_desc[T, V](q: Query[T], field: Column[T, V]) -> Query[T] {
    q.order = field.slot
    q.descending = true
    return q
}

pub fun order_by[T, V](table: &Table[T], field: Column[T, V]) -> Query[T] {
    return order_by(query(table), field)
}

pub fun order_by[T, V](q: Query[T], field: Column[T, V]) -> Query[T] {
    q.order = field.slot
    q.descending = false
    return q
}

pub fun limit[T](table: &Table[T], n: int) -> Query[T] = limit(query(table), n)

pub fun limit[T](q: Query[T], n: int) -> Query[T] {
    q.take = n < 0 ? 0 : n
    return q
}

pub fun offset[T](q: Query[T], n: int) -> Query[T] {
    q.skip = n < 0 ? 0 : n
    return q
}

pub fun select[T, V](table: &Table[T], field: Column[T, V]) -> Projection[T, V] {
    return Projection[T, V]{query: query(table), column: field.slot}
}

pub fun select[T, V](q: Query[T], field: Column[T, V]) -> Projection[T, V] {
    return Projection[T, V]{query: q, column: field.slot}
}

pub fun distinct[T, V](p: Projection[T, V]) -> Projection[T, V] {
    p.distinct_values = true
    return p
}

pub fun group_by[T, V](table: &Table[T], field: Column[T, V]) -> Grouping[T, V] {
    return group_by(query(table), field)
}

pub fun group_by[T, V](q: Query[T], field: Column[T, V]) -> Grouping[T, V] {
    return Grouping[T, V]{query: q, column: field.slot}
}

fun value_key(rel: &Relation, bytes: &string, column: int) -> string or string {
    value := read_cell(rel, bytes, column)?
    kind := rel.kinds[column]
    return ok kind == Kind.Integer || kind == Kind.Boolean ? binary.encode(value.n) : group_key(&value)
}

struct Hit {
    id: int
    key: Cell
}

fun before(a, b: &Hit, descending: bool) -> bool {
    cmp := compare(a.key, b.key)
    return cmp == 0 ? a.id < b.id : (descending ? cmp > 0 : cmp < 0)
}

struct Matches {
    ids: list[int]
    sorted: list[Hit]
    top: int
    count: int
    skip: int
    count_only: bool
    presorted: bool
}

// У ограниченной выборки в корне кучи лежит худшая из нужных строк.
// Без limit выгоднее просто собрать и один раз отсортировать все ключи.
fun keep_best(items: *list[Hit], hit: Hit, top: int, descending: bool) {
    if top < 0 {
        items.push(hit)
        return
    }
    if items.len < top {
        at := items.len
        items.push(hit)
        for at > 0 {
            up := (at - 1) / 2
            if !before(items[up], items[at], descending) {
                break
            }
            items.swap(up, at)
            at = up
        }
        return
    }
    if top == 0 || !before(&hit, items[0], descending) {
        return
    }
    items[0] = hit
    at := 0
    for at * 2 + 1 < top {
        child := at * 2 + 1
        if child + 1 < top && before(items[child], items[child + 1], descending) {
            child += 1
        }
        if !before(items[at], items[child], descending) {
            break
        }
        items.swap(at, child)
        at = child
    }
}

fun consider[T](out: *Matches, rel: &Relation, q: &Query[T], id: int, bytes: &string) -> bool or string {
    if !(match_row(rel, bytes, q.filters)?) {
        return ok false
    }
    if q.order >= 0 && !out.count_only && !out.presorted {
        key := read_cell(rel, bytes, q.order)?
        keep_best(*out.sorted, Hit{id: id, key: key}, out.top, q.descending)
    } else if out.skip > 0 {
        out.skip -= 1
    } else {
        if !out.count_only {
            out.ids.push(id)
        }
        out.count += 1
        if out.count == q.take {
            return ok true
        }
    }
    return ok false
}

// Полный проход не вытесняет из кэша строки, к которым обращаются по ключу.
// Читаем неизменённые байты напрямую, без копии всего списка id.
fun scan[T](out: *Matches, file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, q: &Query[T]) -> void or string {
    for id, bytes in &rel.data {
        if !rel.pending.has(id) && consider(*out, rel, q, id, bytes)? {
            return ok
        }
    }
    for id, loc in &rel.rows {
        if rel.pending.has(id) {
            continue
        }
        if q.filters.len == 0 && (out.count_only || q.order < 0) {
            if consider(*out, rel, q, id, "")? {
                return ok
            }
        } else if loc.cached != 0 {
            if consider(*out, rel, q, id, pages[int(loc.cached) - 1].bytes)? {
                return ok
            }
        } else {
            bytes := read_record(file, crc, rel, loc)?
            if consider(*out, rel, q, id, &bytes)? {
                return ok
            }
        }
    }
    for id, bytes in &rel.pending {
        if bytes.len > 0 && consider(*out, rel, q, id, bytes)? {
            break
        }
    }
    return ok
}

fun page_count(count, skip, take: int) -> int {
    if count <= skip {
        return 0
    }
    available := count - skip
    return take < 0 || take >= available ? available : take
}

// Сколько элементов индекса расположено перед значением включая или исключая его.
fun prefix_count(tree: &Tree, value: int, inclusive: bool) -> int {
    n := 0
    at := tree.root
    for at != 0 {
        node := tree.nodes[int(at)]
        if node.value > value || (inclusive && node.value == value) {
            n += 1 + size_of(tree, node.left)
            at = node.right
        } else {
            at = node.left
        }
    }
    return n
}

fun indexed_page[T](out: *Matches, rel: &Relation, q: &Query[T]) -> bool {
    if !simple_filters(q.filters) {
        return false
    }
    column := q.order
    if out.count_only || column < 0 {
        if q.filters.len == 0 {
            return false
        }
        column = q.filters[0].slot
    } else if !q.descending {
        return false
    }
    for filter in &q.filters {
        if filter.slot != column || filter.op == 1 {
            return false
        }
    }
    for idx in &rel.indexes {
        if !idx.ordered || idx.column != column {
            continue
        }
        start := 0
        end := size_of(idx.tree, idx.tree.root)
        for filter in &q.filters {
            op := filter.op
            if op == 0 || op == 2 || op == 3 {
                left := prefix_count(idx.tree, filter.value.n, op == 2)
                if left > start {
                    start = left
                }
            }
            if op == 0 || op == 4 || op == 5 {
                right := prefix_count(idx.tree, filter.value.n, op != 4)
                if right < end {
                    end = right
                }
            }
        }
        out.count = page_count(end - start, q.skip, q.take)
        if !out.count_only && out.count > 0 {
            start += q.skip
            page_ids(idx.tree, idx.tree.root, *start, out.count, *out.ids)
        }
        return true
    }
    return false
}

// Вторичные индексы сразу учитывают незавершённые изменения транзакции.
// Читаем только подходящие ключи. Для first и any останавливаемся на первом совпадении.
fun candidate[T](out: *Matches, file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, q: &Query[T], id: int) -> bool or string {
    if bytes := &rel.pending.get(id) {
        if bytes.len == 0 {
            return ok false
        }
        return consider(*out, rel, q, id, bytes)
    }
    if bytes := &rel.data.get(id) {
        return consider(*out, rel, q, id, bytes)
    }
    if loc := rel.rows.get(id) {
        if loc.cached != 0 {
            return consider(*out, rel, q, id, pages[int(loc.cached) - 1].bytes)
        }
        bytes := read_record(file, crc, rel, loc)?
        return consider(*out, rel, q, id, &bytes)
    }
    return ok false
}

fun scan_equal[T](out: *Matches, file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, q: &Query[T], tree: &Tree, at: i32, value: int) -> bool or string {
    if at == 0 {
        return ok false
    }
    node := tree.nodes[int(at)]
    if value >= node.value && scan_equal(*out, file, crc, pages, rel, q, tree, node.left, value)? {
        return ok true
    }
    if value == node.value && candidate(*out, file, crc, pages, rel, q, node.id)? {
        return ok true
    }
    if value <= node.value {
        return scan_equal(*out, file, crc, pages, rel, q, tree, node.right, value)
    }
    return ok false
}

// Descending values, ascending ids on ties, just like before(). A bounded
// query stops as soon as skip + take rows pass the complete predicate.
fun scan_ordered[T](out: *Matches, file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, q: &Query[T], tree: &Tree, at: i32) -> bool or string {
    if at == 0 {
        return ok false
    }
    node := tree.nodes[int(at)]
    if scan_ordered(*out, file, crc, pages, rel, q, tree, node.left)? {
        return ok true
    }
    if candidate(*out, file, crc, pages, rel, q, node.id)? {
        return ok true
    }
    return scan_ordered(*out, file, crc, pages, rel, q, tree, node.right)
}

fun indexed_scan[T](out: *Matches, file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, q: &Query[T]) -> bool or string {
    plain := simple_filters(q.filters)
    for filter in &q.filters {
        if plain && filter.slot == rel.id_column && filter.op == 0 {
            _ = candidate(*out, file, crc, pages, rel, q, filter.value.n)?
            return ok true
        }
    }
    for filter in &q.filters {
        if !plain || filter.op != 0 {
            continue
        }
        for idx in &rel.indexes {
            if idx.column != filter.slot {
                continue
            }
            if idx.ordered {
                _ = scan_equal(*out, file, crc, pages, rel, q, idx.tree, idx.tree.root, filter.value.n)?
                return ok true
            }
            key := group_key(filter.value)
            if ids := &idx.groups.get(key) {
                if q.filters.len == 1 && (q.order < 0 || out.count_only) {
                    out.count = page_count(ids.len, q.skip, q.take)
                    if !out.count_only {
                        out.ids.reserve(out.count)
                        for i in 0..out.count {
                            out.ids.push(ids[q.skip + i])
                        }
                    }
                    return ok true
                }
                for id in &ids {
                    if candidate(*out, file, crc, pages, rel, q, id)? {
                        break
                    }
                }
            }
            return ok true
        }
    }
    if !out.count_only && q.order >= 0 && q.descending {
        for idx in &rel.indexes {
            if idx.ordered && idx.column == q.order {
                out.presorted = true
                _ = scan_ordered(*out, file, crc, pages, rel, q, idx.tree, idx.tree.root)?
                return ok true
            }
        }
    }
    return ok false
}

fun collect_matches[T](store: &Store, q: &Query[T], count_only: bool) -> Matches or string {
    out := Matches{skip: q.skip, top: -1, count_only: count_only}
    if q.take == 0 {
        return ok out
    }
    slot := q.table.slot
    if count_only && q.filters.len == 0 {
        out.count = page_count(table_size(store.tables[slot]), q.skip, q.take)
        return ok out
    }
    if indexed_page(*out, store.tables[slot], q) {
        return ok out
    }
    if q.take >= 0 && q.skip <= 9223372036854775807 - q.take {
        out.top = q.skip + q.take
    }
    if !indexed_scan(*out, store.file, store.crc, store.pages, store.tables[slot], q)? {
        scan(*out, store.file, store.crc, store.pages, store.tables[slot], q)?
    }
    if out.sorted.len > 0 {
        sort.with(*out.sorted, q.descending, before)
        for hit in &out.sorted {
            if out.skip > 0 {
                out.skip -= 1
            } else {
                out.ids.push(hit.id)
            }
        }
        out.count = out.ids.len
    }
    return ok out
}

fun find[T](store: &Store, q: &Query[T]) -> list[int] or string {
    result := collect_matches(store, q, false)?
    return ok result.ids.take()
}

pub fun all[T](table: &Table[T]) -> list[T] or string = all(query(table))

pub fun all[T](q: &Query[T]) -> list[T] or string {
    check_access(q.table)?
    rows: list[T]
    fills: Fills
    defer {
        publish(q.table, *fills)
    }
    lock session := &q.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        ids := find(session.store, q)?
        rows.reserve(ids.len)
        for id in &ids {
            row: T
            read_value(session.store, q.table.slot, id, *row, *fills)?
            rows.push(row)
        }
    }
    return ok rows
}

pub fun all[T, V](p: &Projection[T, V]) -> list[V] or string {
    check_access(p.query.table)?
    values: list[V]
    seen: map[string, bool]
    fills: Fills
    defer {
        publish(p.query.table, *fills)
    }
    lock session := &p.query.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        slot := p.query.table.slot
        ids := find(session.store, p.query)?
        values.reserve(ids.len)
        for id in &ids {
            bytes := fetch(session.store, slot, id, *fills)?
            if p.distinct_values {
                key := value_key(session.store.tables[slot], &bytes, p.column)?
                if seen.has(key) {
                    continue
                }
                seen[key] = true
            }
            start := position(session.store.tables[slot], &bytes, p.column)?
            end := start
            skip(&bytes, *end, session.store.tables[slot].kinds[p.column])?
            value: V
            unsafe {
                binary.decode(bytes[start..end], *value, max_alloc: max_frame)?
            }
            values.push(value)
        }
    }
    return ok values
}

pub fun count[T, V](grouping: &Grouping[T, V]) -> list[Group[V]] or string {
    check_access(grouping.query.table)?
    out: list[Group[V]]
    positions: map[string, int]
    fills: Fills
    defer { publish(grouping.query.table, *fills) }
    lock session := &grouping.query.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer { end_read(session.store) }
        slot := grouping.query.table.slot
        ids := find(session.store, grouping.query)?
        for id in &ids {
            bytes := fetch(session.store, slot, id, *fills)?
            key := value_key(session.store.tables[slot], &bytes, grouping.column)?
            if at := positions.get(key) {
                out[at].count += 1
            } else {
                start := position(session.store.tables[slot], &bytes, grouping.column)?
                end := start
                skip(&bytes, *end, session.store.tables[slot].kinds[grouping.column])?
                value: V
                unsafe { binary.decode(bytes[start..end], *value, max_alloc: max_frame)? }
                positions[key] = out.len
                out.push(Group[V]{key: value, count: 1})
            }
        }
    }
    return ok out
}

pub fun first[T](q: Query[T]) -> T or string {
    if q.take != 0 {
        q.take = 1
    }
    rows := all(&q)?
    if rows.len == 0 {
        return fail "db: not found"
    }
    return ok rows[0].take()
}

pub fun count[T](q: &Query[T]) -> int or string {
    check_access(q.table)?
    lock session := &q.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        matches := collect_matches(session.store, q, true)?
        return ok matches.count
    }
}

pub fun any[T, V](table: &Table[T], field: Column[T, V], value: &V) -> bool or string {
    return ok count(limit(where(table, field, value), 1))? != 0
}

pub fun any[T, V](q: Query[T], field: Column[T, V], value: &V) -> bool or string {
    if q.take != 0 {
        q.take = 1
    }
    return ok count(where(q, field, value))? != 0
}

pub fun any_terms[T](table: &Table[T], terms: list[Condition]) -> bool or string {
    return ok count(limit(where_terms(table, terms), 1))? != 0
}

pub fun any_terms[T](q: Query[T], terms: list[Condition]) -> bool or string {
    if q.take != 0 {
        q.take = 1
    }
    return ok count(where_terms(q, terms))? != 0
}

// Плотный AVL-индекс. Узел занимает 32 байта, нулевой номер — пустое поддерево.
// Счётчик в узле позволяет пропустить произвольное число лидеров за O(log n).
struct Node {
    value: int
    id: int
    left: i32
    right: i32
    height: i32
    count: i32
}

struct Tree {
    nodes: list[Node]
    root: i32
    free: i32
}

fun height(t: &Tree, at: i32) -> i32 = at == 0 ? 0 : t.nodes[int(at)].height

fun size_of(t: &Tree, at: i32) -> int = at == 0 ? 0 : int(t.nodes[int(at)].count)

fun refresh(t: *Tree, at: i32) {
    n := t.nodes[int(at)]
    a := height(t, n.left)
    b := height(t, n.right)
    t.nodes[int(at)].height = 1 + (a > b ? a : b)
    total := size_of(t, n.left) + size_of(t, n.right) + 1
    t.nodes[int(at)].count = i32(total)
}

fun rotate_left(t: *Tree, at: i32) -> i32 {
    top := t.nodes[int(at)].right
    t.nodes[int(at)].right = t.nodes[int(top)].left
    t.nodes[int(top)].left = at
    refresh(*t, at)
    refresh(*t, top)
    return top
}

fun rotate_right(t: *Tree, at: i32) -> i32 {
    top := t.nodes[int(at)].left
    t.nodes[int(at)].left = t.nodes[int(top)].right
    t.nodes[int(top)].right = at
    refresh(*t, at)
    refresh(*t, top)
    return top
}

fun balance(t: *Tree, at: i32) -> i32 {
    refresh(*t, at)
    node := t.nodes[int(at)]
    diff := height(t, node.left) - height(t, node.right)
    if diff > 1 {
        n := t.nodes[int(node.left)]
        if height(t, n.left) < height(t, n.right) {
            top := rotate_left(*t, node.left)
            t.nodes[int(at)].left = top
        }
        return rotate_right(*t, at)
    }
    if diff < -1 {
        n := t.nodes[int(node.right)]
        if height(t, n.right) < height(t, n.left) {
            top := rotate_right(*t, node.right)
            t.nodes[int(at)].right = top
        }
        return rotate_left(*t, at)
    }
    return at
}

fun earlier(value, id: int, node: Node) -> bool {
    return value > node.value || (value == node.value && id < node.id)
}

fun add_node(t: *Tree, at: i32, value, id: int) -> i32 {
    if at == 0 {
        fresh := Node{value: value, id: id, height: 1, count: 1}
        if t.free != 0 {
            pos := t.free
            t.free = t.nodes[int(pos)].left
            t.nodes[int(pos)] = fresh
            return pos
        }
        if t.nodes.len == 0 {
            t.nodes.push(Node{})
        }
        t.nodes.push(fresh)
        return i32(t.nodes.len - 1)
    }
    n := t.nodes[int(at)]
    if earlier(value, id, n) {
        child := add_node(*t, n.left, value, id)
        t.nodes[int(at)].left = child
    } else {
        child := add_node(*t, n.right, value, id)
        t.nodes[int(at)].right = child
    }
    return balance(*t, at)
}

fun remove_node(t: *Tree, at: i32, value, id: int) -> i32 {
    if at == 0 {
        return 0
    }
    n := t.nodes[int(at)]
    if n.value == value && n.id == id {
        if n.left == 0 || n.right == 0 {
            t.nodes[int(at)].left = t.free
            t.free = at
            return n.left == 0 ? n.right : n.left
        }
        next := t.nodes[int(n.right)]
        for next.left != 0 {
            next = t.nodes[int(next.left)]
        }
        t.nodes[int(at)].value = next.value
        t.nodes[int(at)].id = next.id
        child := remove_node(*t, n.right, next.value, next.id)
        t.nodes[int(at)].right = child
    } else if earlier(value, id, n) {
        child := remove_node(*t, n.left, value, id)
        t.nodes[int(at)].left = child
    } else {
        child := remove_node(*t, n.right, value, id)
        t.nodes[int(at)].right = child
    }
    return balance(*t, at)
}

fun same_value(t: &Tree, value: int) -> int? {
    at := t.root
    for at != 0 {
        n := t.nodes[int(at)]
        if value == n.value {
            return n.id
        }
        at = value > n.value ? n.left : n.right
    }
    return none
}

fun page_ids(t: &Tree, at: i32, skip_count: *int, limit_count: int, ids: *list[int]) {
    if at == 0 || ids.len == limit_count {
        return
    }
    n := t.nodes[int(at)]
    if skip_count >= int(n.count) {
        skip_count -= int(n.count)
        return
    }
    page_ids(t, n.left, *skip_count, limit_count, *ids)
    if ids.len == limit_count {
        return
    }
    if skip_count == 0 {
        ids.push(n.id)
    } else {
        skip_count -= 1
    }
    page_ids(t, n.right, *skip_count, limit_count, *ids)
}

fun tree_rank(t: &Tree, value, id: int) -> int or string {
    at := t.root
    rank := 1
    for at != 0 {
        n := t.nodes[int(at)]
        if earlier(value, id, n) {
            at = n.left
        } else {
            rank += size_of(t, n.left)
            if value == n.value && id == n.id {
                return ok rank
            }
            rank += 1
            at = n.right
        }
    }
    return fail "db: not found"
}

// Нормализуем знаки нуля и представления NaN перед хешированием f64.
fun group_key(value: &Cell) -> string {
    if value.x == 0.0 {
        return value.text.clone()
    }
    if math.is_nan(value.x) {
        return "nan"
    }
    return binary.encode(value.x)
}

fun conflict(idx: &Index, key: &Cell, id: int) -> bool {
    if !idx.unique {
        return false
    }
    if idx.ordered {
        if found := same_value(idx.tree, key.n) {
            return found != id
        }
    } else {
        text := group_key(key)
        if group_ids := &idx.groups.get(text) {
            return group_ids.len > 0 && group_ids[0] != id
        }
    }
    return false
}

fun add_key(idx: *Index, key: &Cell, id: int) {
    if idx.ordered {
        root := idx.tree.root
        next := add_node(*idx.tree, root, key.n, id)
        idx.tree.root = next
    } else {
        text := group_key(key)
        idx.groups[text].push(id)
    }
}

fun remove_key(idx: *Index, key: &Cell, id: int) {
    if idx.ordered {
        root := idx.tree.root
        next := remove_node(*idx.tree, root, key.n, id)
        idx.tree.root = next
    } else {
        text := group_key(key)
        if ids := *idx.groups.get(text) {
            for i in 0..ids.len {
                if ids[i] == id {
                    ids.remove(i)
                    break
                }
            }
        }
        if idx.groups.has(text) && idx.groups[text].len == 0 {
            idx.groups.remove(text)
        }
    }
}

fun reverse_change(idx: *Index, change: &Change) {
    if change.added {
        remove_key(*idx, change.next, change.id)
    }
    if change.had {
        add_key(*idx, change.old, change.id)
    }
}

// Сначала проверяем все ограничения строки. Если один ключ не подходит,
// остальные индексы и журнал уже принятых изменений должны остаться целыми.
fun plan_keys(undo: *list[Change], used: int, rel: &Relation, slot, id: int, old, bytes: &string) -> int or string {
    had := old.len != 0
    budget := used
    for i, idx in &rel.indexes {
        change := Change{slot: slot, which: i, id: id, had: had, added: bytes.len != 0}
        if had {
            change.old = read_cell(rel, old, idx.column)?
        }
        if change.added {
            change.next = read_cell(rel, bytes, idx.column)?
            if had && compare(change.old, change.next) == 0 {
                continue
            }
            if conflict(idx, change.next, id) {
                return fail "db: duplicate unique key"
            }
        }
        // Одна строка может меняться много раз до фиксации. Для неё хранится
        // только последнее тело, но откатывать нужно каждую смену ключа.
        budget += 128 + change.old.text.len + change.next.text.len
        if budget > max_frame {
            return fail "db: index undo log exceeds 64 MiB"
        }
        undo.push(change)
    }
    return ok budget
}

fun collect_keys(store: *Store, slot, id: int, bytes: &string) -> int or string {
    if old := &store.tables[slot].pending.get(id) {
        return plan_keys(*store.undo, store.undo_bytes, store.tables[slot], slot, id, old, bytes)
    }
    if old := &store.tables[slot].data.get(id) {
        return plan_keys(*store.undo, store.undo_bytes, store.tables[slot], slot, id, old, bytes)
    }
    if loc := store.tables[slot].rows.get(id) {
        if loc.cached != 0 {
            store.cache_hits.add(1)
            at := int(loc.cached) - 1
            touch(store, at)
            return plan_keys(*store.undo, store.undo_bytes, store.tables[slot], slot, id, store.pages[at].bytes, bytes)
        }
        store.cache_misses.add(1)
        old := cold(store, slot, loc)?
        return plan_keys(*store.undo, store.undo_bytes, store.tables[slot], slot, id, &old, bytes)
    }
    return plan_keys(*store.undo, store.undo_bytes, store.tables[slot], slot, id, "", bytes)
}

fun update_keys(store: *Store, slot, id: int, bytes: &string, keep_undo: bool) -> void or string {
    if store.tables[slot].indexes.len == 0 {
        return ok
    }
    start := store.undo.len
    switch result in collect_keys(*store, slot, id, bytes) {
    case fail:
        for store.undo.len > start {
            store.undo.remove(store.undo.len - 1)
        }
        return fail result
    case ok:
        if keep_undo {
            store.undo_bytes = result
        }
    }
    for i in start..store.undo.len {
        change := &store.undo[i]
        if change.had {
            remove_key(*store.tables[slot].indexes[change.which], change.old, id)
        }
        if change.added {
            add_key(*store.tables[slot].indexes[change.which], change.next, id)
        }
    }
    if !keep_undo {
        store.undo.clear()
    }
    return ok
}

fun index_row(idx: *Index, rel: &Relation, id: int, bytes: &string) -> void or string {
    key := read_cell(rel, bytes, idx.column)?
    if conflict(idx, &key, id) {
        return fail "db: duplicate unique key"
    }
    add_key(*idx, &key, id)
    return ok
}

// Индекс строится при открытии или вне транзакции. Кэш сохраняет рабочий набор.
fun build_keys(file: &os.File, crc: &u32[256], pages: &list[Page], rel: &Relation, spec: KeySpec) -> Index or string {
    kind := rel.kinds[spec.column]
    idx := Index{column: spec.column, unique: spec.unique, ordered: kind == Kind.Integer || kind == Kind.Boolean}
    if idx.ordered {
        idx.tree.nodes.reserve(table_size(rel) + 1)
    }
    for id, bytes in &rel.data {
        index_row(*idx, rel, id, bytes)?
    }
    for id, loc in &rel.rows {
        if loc.cached != 0 {
            index_row(*idx, rel, id, pages[int(loc.cached) - 1].bytes)?
        } else {
            bytes := read_record(file, crc, rel, loc)?
            index_row(*idx, rel, id, &bytes)?
        }
    }
    return ok idx
}

fun build_index(store: *Store, slot: int, spec: KeySpec) -> Index or string {
    return build_keys(store.file, store.crc, store.pages, store.tables[slot], spec)
}

fun create_index[T](table: &Table[T], column: int, distinct_key: bool) -> void or string {
    check_access(table)?
    slot := table.slot
    lock session := *table.link {
        if !session.active || session.tx {
            return fail "db: indexes must be declared outside a transaction"
        }
        if column == session.store.tables[slot].id_column {
            distinct_key = true
        }
        for key in &session.store.tables[slot].keys {
            if key.column == column {
                if !key.unique && distinct_key {
                    return fail "db: existing index is not unique"
                }
                return ok
            }
        }
        spec := KeySpec{column: column, unique: distinct_key}
        idx := build_index(*session.store, slot, spec)?
        session.store.tables[slot].keys.push(spec)
        session.store.tables[slot].changed = true
        switch reason in commit(*session.store) {
        case fail:
            session.store.tables[slot].keys.pop()
            session.store.tables[slot].changed = false
            return fail reason
        case ok:
            session.store.tables[slot].indexes.push(idx)
            return ok
        }
    }
}

pub fun index[T, V](table: &Table[T], field: Column[T, V]) -> void or string = create_index(table, field.slot, false)

pub fun unique[T, V](table: &Table[T], field: Column[T, V]) -> void or string = create_index(table, field.slot, true)

pub fun rank[T](q: &Query[T], id: int) -> int or string {
    check_access(q.table)?
    if q.order < 0 || !q.descending || q.filters.len != 0 || q.skip != 0 || q.take >= 0 {
        return fail "db: rank requires order_by_desc without a filter, offset or limit"
    }
    slot := q.table.slot
    fills: Fills
    defer {
        publish(q.table, *fills)
    }
    lock session := &q.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        bytes := fetch(session.store, slot, id, *fills)?
        key := read_cell(session.store.tables[slot], &bytes, q.order)?
        for idx in &session.store.tables[slot].indexes {
            if idx.column == q.order && idx.ordered {
                return tree_rank(idx.tree, key.n, id)
            }
        }
        return fail "db: rank requires an index on an integer column"
    }
}

pub fun contains[T](table: &Table[T], id: int) -> bool or string {
    check_access(table)?
    lock session := &table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        return ok exists(session.store.tables[table.slot], id)
    }
}

pub fun upsert[T](table: &Table[T], row: &T) -> void or string {
    check_access(table)?
    key := row_id(row)
    bytes := binary.encode(row)
    lock session := *table.link {
        if !session.active {
            return fail "db: closed"
        }
        return put(*session, table.slot, key, bytes)
    }
}

pub fun get_many[T](table: &Table[T], ids: &list[int]) -> list[T] or string {
    check_access(table)?
    out: list[T]
    fills: Fills
    defer {
        publish(table, *fills)
    }
    lock session := &table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        out.reserve(ids.len)
        for id in &ids {
            row: T
            read_value(session.store, table.slot, id, *row, *fills)?
            out.push(row)
        }
    }
    return ok out
}

fun abort_batch(session: *Session, nested: bool) {
    discard(*session.store)
    session.tx = nested
    session.failed = nested
}

fun finish_batch(session: *Session, nested: bool) -> void or string {
    session.tx = nested
    if !nested {
        commit(*session.store)?
    }
    return ok
}

pub fun insert_all[T](table: &Table[T], rows: &list[T]) -> void or string {
    check_access(table)?
    lock session := *table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        nested := session.tx
        session.tx = true
        errdefer abort_batch(*session, nested)
        for row in &rows {
            id := row_id(row)
            if exists(session.store.tables[table.slot], id) {
                return fail "db: duplicate id"
            }
            put(*session, table.slot, id, binary.encode(row))?
        }
        finish_batch(*session, nested)?
    }
    return ok
}

// Порядок и повторения ключей значимы. Один захват, одна фиксация на весь список.
pub fun update_many[T](table: &Table[T], ids: &list[int], edit: fun(*T)) -> void or string {
    check_access(table)?
    lock session := *table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        slot := table.slot
        nested := session.tx
        session.tx = true
        errdefer abort_batch(*session, nested)
        for id in &ids {
            row: T
            read_for_edit(session.store, slot, id, *row)?
            edit(*row)
            save_edit(*session, slot, id, &row)?
        }
        finish_batch(*session, nested)?
    }
    return ok
}

pub fun update[T](q: &Query[T], edit: fun(*T)) -> void or string {
    check_access(q.table)?
    slot := q.table.slot
    lock session := *q.table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        ids := find(session.store, q)?
        nested := session.tx
        session.tx = true
        errdefer abort_batch(*session, nested)
        for id in &ids {
            row: T
            read_for_edit(session.store, slot, id, *row)?
            edit(*row)
            save_edit(*session, slot, id, &row)?
        }
        finish_batch(*session, nested)?
    }
    return ok
}

pub fun delete[T](q: &Query[T]) -> void or string {
    check_access(q.table)?
    slot := q.table.slot
    lock session := *q.table.link {
        if !session.active || session.failed {
            return fail "db: inactive session"
        }
        ids := find(session.store, q)?
        nested := session.tx
        session.tx = true
        errdefer abort_batch(*session, nested)
        for id in &ids {
            put(*session, slot, id, "")?
        }
        finish_batch(*session, nested)?
    }
    return ok
}

enum Operation {
    Sum,
    Average,
    Min,
    Max
}

fun reduce[T](q: &Query[T], column: int, op: Operation) -> Cell or string {
    check_access(q.table)?
    slot := q.table.slot
    fills: Fills
    defer {
        publish(q.table, *fills)
    }
    lock session := &q.table.link {
        if !session.active {
            return fail "db: closed"
        }
        begin_read(session.store)
        defer {
            end_read(session.store)
        }
        ids := find(session.store, q)?
        if ids.len == 0 && op != Operation.Sum {
            return fail "db: empty selection"
        }
        result: Cell
        for i, id in &ids {
            bytes := fetch(session.store, slot, id, *fills)?
            key := read_cell(session.store.tables[slot], &bytes, column)?
            switch op {
            case Operation.Average:
                result.x += (key.x + f64(key.n)) / f64(ids.len)
            case Operation.Sum:
                if (key.n > 0 && result.n > 9223372036854775807 - key.n) || (key.n < 0 && result.n < -9223372036854775808 - key.n) {
                    return fail "db: integer sum overflow"
                }
                result.n += key.n
                result.x += key.x
            case Operation.Min:
                if i == 0 || compare(&key, &result) < 0 {
                    result = key
                }
            case Operation.Max:
                if i == 0 || compare(&key, &result) > 0 {
                    result = key
                }
            }
        }
        return ok result
    }
}

fun assign_number(result: *int, value: &Cell) {
    result = value.n
}

fun assign_number(result: *f64, value: &Cell) {
    result = value.x
}

fun aggregate[T, V](q: &Query[T], column: Column[T, V], op: Operation) -> V or string {
    result: V
    value := reduce(q, column.slot, op)?
    assign_number(*result, &value)
    return ok result
}

pub fun sum[T, V](q: &Query[T], field: Column[T, V]) -> V or string = aggregate(q, field, Operation.Sum)

pub fun sum[T, V](table: &Table[T], field: Column[T, V]) -> V or string = aggregate(query(table), field, Operation.Sum)

pub fun min[T, V](q: &Query[T], field: Column[T, V]) -> V or string = aggregate(q, field, Operation.Min)

pub fun min[T, V](table: &Table[T], field: Column[T, V]) -> V or string = aggregate(query(table), field, Operation.Min)

pub fun max[T, V](q: &Query[T], field: Column[T, V]) -> V or string = aggregate(q, field, Operation.Max)

pub fun max[T, V](table: &Table[T], field: Column[T, V]) -> V or string = aggregate(query(table), field, Operation.Max)

pub fun avg[T, V](q: &Query[T], field: Column[T, V]) -> f64 or string {
    value := reduce(q, field.slot, Operation.Average)?
    return ok value.x
}

pub fun avg[T, V](table: &Table[T], field: Column[T, V]) -> f64 or string = avg(query(table), field)

// Наблюдатель хранит только дескриптор, наружу доступны только метаданные.
pub struct Monitor {
    link: mutex[Session]
    ready: bool
}

pub fun monitor[S](game: &S) -> Monitor or string {
    link := source(game)?
    lock session := &link {
        if !session.active || session.tx {
            return fail "db: monitor needs an open database"
        }
    }
    return ok Monitor{link: link, ready: true}
}

pub fun snapshot(m: &Monitor) -> Info or string {
    if !m.ready || m.link.held_by_me() {
        return fail "db: inactive monitor"
    }
    lock session := &m.link {
        if !session.active {
            return fail "db: closed"
        }
        return ok describe(session.store)
    }
}
