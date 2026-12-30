// The CLI accepts database keys only from private files.
import (
    "std:db"
    "std:dbadmin"
    "std:fmt"
    "std:os"
    "std:strings"
)

fun usage() {
    fmt.println("kontur db info FILE")
    fmt.println("kontur db check FILE")
    fmt.println("kontur db keygen KEY_FILE")
    fmt.println("kontur db compact FILE NEW_FILE")
    fmt.println("kontur db info --connect 127.0.0.1:PORT --key-file KEY_FILE")
    fmt.println("kontur db info --connect 127.0.0.1:PORT --config SERVICE.conf")
}

fun show(meta: &db.Info, live, english: bool) {
    fmt.println((english ? "Tables {meta.tables.len}  ·  transactions {meta.commits}  ·  file {meta.file_bytes} B" : "Таблиц {meta.tables.len}  ·  транзакций {meta.commits}  ·  файл {meta.file_bytes} Б"))
    if live && meta.memory {
        fmt.println((english ? "All rows are in memory" : "Все строки в оперативной памяти"))
    } else if live {
        fmt.println((english ? "Cached rows {meta.cache_rows}  ·  {meta.cache_bytes} of {meta.cache_limit} B" : "В кэше {meta.cache_rows} строк  ·  {meta.cache_bytes} из {meta.cache_limit} Б"))
        fmt.println((english ? "Cache hits {meta.cache_hits}  ·  file reads {meta.cache_misses}" : "Попаданий {meta.cache_hits}  ·  чтений из файла {meta.cache_misses}"))
    }
    for table in &meta.tables {
        fmt.println((english ? "{table.name}  ·  rows {table.rows}  ·  indexes {table.indexes}" : "{table.name}  ·  строк {table.rows}  ·  индексов {table.indexes}"))
        fmt.println("  {table.columns}")
    }
}

fun db_command(args: &list[string], english: bool) -> void or string {
    if args.len == 1 || (args.len == 2 && (args[1] == "help" || args[1] == "--help" || args[1] == "-h")) {
        usage()
        return ok
    }
    if args.len == 3 {
        switch args[1] {
        case "info":
            meta := db.inspect(args[2])?
            show(&meta, false, english)
            return ok
        case "check":
            meta := db.inspect(args[2])?
            fmt.println((english ? "OK  ·  tables {meta.tables.len}  ·  transactions {meta.commits}  ·  verified {meta.file_bytes} B" : "OK  ·  таблиц {meta.tables.len}  ·  транзакций {meta.commits}  ·  проверено {meta.file_bytes} Б"))
            return ok
        case "keygen":
            dbadmin.keygen(args[2])?
            fmt.println((english ? "Created a private key file" : "Создан закрытый файл ключа"))
            return ok
        }
    }
    if args.len == 4 && args[1] == "compact" {
        db.compact(args[2], args[3])?
        meta := db.inspect(args[3])?
        fmt.println((english ? "Verified the new copy  ·  tables {meta.tables.len}  ·  file {meta.file_bytes} B" : "Новая копия проверена  ·  таблиц {meta.tables.len}  ·  файл {meta.file_bytes} Б"))
        return ok
    }
    if args.len == 6 && args[1] == "info" && args[2] == "--connect" {
        if !strings.starts(args[3], "127.0.0.1:") {
            return fail (english ? "db: only 127.0.0.1 is allowed. Use an SSH tunnel for a remote server" : "db: только 127.0.0.1, для удалённого сервера откройте SSH-туннель")
        }
        port := strings.parse_int(args[3][10..])?
        key_file: string
        if args[4] == "--key-file" {
            key_file = args[5].clone()
        } else if args[4] == "--config" {
            config := db.read_config(args[5])?
            if !config.admin.enabled {
                return fail (english ? "db: diagnostics are disabled" : "db: диагностика отключена")
            }
            key_file = config.admin.key_file.take()
        } else {
            return fail (english ? "db: expected --config or --key-file" : "db: нужен --config или --key-file")
        }
        meta := dbadmin.info(port, &key_file)?
        show(&meta, true, english)
        return ok
    }
    usage()
    return fail (english ? "db: check the command arguments" : "db: проверьте аргументы команды")
}

fun main(args: list[string]) {
    english := (os.env("KONTUR_LANG") or "en") != "ru"
    switch reason in db_command(&args, english) {
    case ok:
    case fail:
        fmt.println("kontur: {reason}")
        os.exit(1)
    }
}
