// не для: web
import (
    "std:db"
    "std:json"
    "std:os"
    "std:serverops"
    "std:time"
)

struct Row {
    id: int
    score: int
}

struct Game {
    rows: db.Table[Row]
}

fun save(path: &string) -> void or string {
    file := os.open(path, os.Mode.Write)?
    os.lock_file(*file)?
    os.write(*file, "saved")?
    return fail "leave early"
}

@test fun buffered_file_releases_on_error() -> void or string {
    path := "auto-file-{time.now()}.tmp"
    defer {
        _ = os.remove(&path)
    }
    _ = save(&path)
    assert(os.read_file(&path)? == "saved")
    file := os.open(&path, os.Mode.ReadWrite)?
    os.lock_file(*file)?
    os.close(*file)?
    os.close(*file)?
    return ok
}

fun open_game(path: &string) -> Game or string {
    game: Game = db.open(path)?
    game.rows.insert(Row{id: 7, score: 42})?
    return ok game.clone()
}

@test fun last_schema_owner_releases_database_lock() -> void or string {
    path := "auto-db-{time.now()}.kdb"
    defer {
        _ = os.remove(&path)
    }
    {
        kept := open_game(&path)?
        assert((kept.rows.get(7)?).score == 42)
        switch db.inspect(&path) {
        case ok:
            return fail "database lock lost"
        case fail:
        }
    }
    checked := db.inspect(&path)?
    assert(checked.tables.len == 1)
    reopened: Game = db.open(&path, create: false)?
    assert((reopened.rows.get(7)?).score == 42)
    return ok
}

@test fun monitor_publishes_stopped_when_its_owner_leaves() -> void or string {
    dir := os.env("KONTUR_STATUS_DIR") or ".".clone()
    if dir == "off" {
        return ok
    }
    service := "auto-status-{time.now()}"
    path := os.path_join(&dir, ".kontur-{service}.json")
    defer {
        _ = os.remove(&path)
    }
    {
        monitor := serverops.start(&service, &dir)
        snapshot: serverops.Snapshot
        json.decode(os.read_file(&path)?, *snapshot)?
        assert(snapshot.running)
        serverops.tick(*monitor, 3, active: 2)
    }
    snapshot: serverops.Snapshot
    json.decode(os.read_file(&path)?, *snapshot)?
    assert(!snapshot.running && snapshot.active == 0)
    return ok
}
