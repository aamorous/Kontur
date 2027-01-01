#include "reader.h"
#include <stdlib.h>
#include <string.h>

#if defined(__ANDROID__)
#include "android.inc"
#elif defined(__linux__) || defined(__APPLE__)
#include <dlfcn.h>

// Resolve the read cursor only during an import. New saves work on systems
// without SQLite. There is no writer, SQL extension or bundled database.
typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef long long ks_sql_i64;
typedef struct {
    void *library;
    sqlite3 *db;
    sqlite3_stmt *cursor;
    int (*open_v2)(const char *, sqlite3 **, int, const char *);
    int (*prepare_v2)(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
    int (*stmt_readonly)(sqlite3_stmt *);
    int (*step)(sqlite3_stmt *);
    int (*column_type)(sqlite3_stmt *, int);
    ks_sql_i64 (*column_int64)(sqlite3_stmt *, int);
    const unsigned char *(*column_text)(sqlite3_stmt *, int);
    int (*column_bytes)(sqlite3_stmt *, int);
    int (*column_count)(sqlite3_stmt *);
    int (*finalize)(sqlite3_stmt *);
    int (*close)(sqlite3 *);
    int reading;
} ks_reader;

void ks_reader_close(void *reader) {
    ks_reader *r = reader;
    if (!r) return;
    if (r->cursor) r->finalize(r->cursor);
    if (r->db) r->close(r->db);
    if (r->library) dlclose(r->library);
    free(r);
}

void *ks_reader_open(const char *file) {
    if (!file || !file[0]) return NULL;
    ks_reader *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
#if defined(__APPLE__)
    r->library = dlopen("/usr/lib/libsqlite3.dylib", RTLD_LOCAL | RTLD_NOW);
#else
    r->library = dlopen("libsqlite3.so.0", RTLD_LOCAL | RTLD_NOW);
#endif
    if (!r->library) goto fail;
#define KS_SQL_LOAD(name) do { \
        void *address = dlsym(r->library, "sqlite3_" #name); \
        if (!address) goto fail; \
        memcpy(&r->name, &address, sizeof(r->name)); \
    } while (0)
    KS_SQL_LOAD(open_v2);
    KS_SQL_LOAD(prepare_v2);
    KS_SQL_LOAD(stmt_readonly);
    KS_SQL_LOAD(step);
    KS_SQL_LOAD(column_type);
    KS_SQL_LOAD(column_int64);
    KS_SQL_LOAD(column_text);
    KS_SQL_LOAD(column_bytes);
    KS_SQL_LOAD(column_count);
    KS_SQL_LOAD(finalize);
    KS_SQL_LOAD(close);
#undef KS_SQL_LOAD
    if (r->open_v2(file, &r->db, 1 /* SQLITE_OPEN_READONLY */, NULL) != 0) goto fail;
    return r;
fail:
    ks_reader_close(r);
    return NULL;
}

int ks_reader_select(void *reader, const char *query) {
    ks_reader *r = reader;
    if (!r || !query || strncmp(query, "select ", 7)) return 0;
    if (r->cursor) r->finalize(r->cursor);
    r->cursor = NULL;
    r->reading = 0;
    const char *tail = NULL;
    if (r->prepare_v2(r->db, query, -1, &r->cursor, &tail) != 0 || !r->cursor) return 0;
    if (!r->stmt_readonly(r->cursor) || (tail && *tail)) {
        r->finalize(r->cursor);
        r->cursor = NULL;
        return 0;
    }
    return 1;
}

int ks_reader_next(void *reader) {
    ks_reader *r = reader;
    if (!r || !r->cursor) return -1;
    int result = r->step(r->cursor);
    r->reading = result == 100; // SQLITE_ROW
    if (r->reading) return 1;
    int done = r->finalize(r->cursor);
    r->cursor = NULL;
    return result == 101 && !done ? 0 : -1; // SQLITE_DONE
}

static int ks_reader_has(ks_reader *r, int column, int type) {
    return r && r->reading && column >= 0 && column < r->column_count(r->cursor)
        && r->column_type(r->cursor, column) == type;
}

int ks_reader_integer(void *reader, int column, int64_t *value) {
    ks_reader *r = reader;
    if (!value || !ks_reader_has(r, column, 1)) return 0;
    *value = (int64_t)r->column_int64(r->cursor, column);
    return 1;
}

const unsigned char *ks_reader_text(void *reader, int column, int *length) {
    ks_reader *r = reader;
    if (!length || !ks_reader_has(r, column, 3)) return NULL;
    const unsigned char *text = r->column_text(r->cursor, column);
    if (text) *length = r->column_bytes(r->cursor, column);
    return text;
}
#endif
