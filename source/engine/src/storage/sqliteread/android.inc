// Android does not export its private SQLite library through the NDK.
// Use the public SQLiteDatabase and Cursor APIs on the importing thread.
#include <android/native_activity.h>
#include <jni.h>

extern const void *wnd_android_get_native_activity(void);

typedef struct {
    JavaVM *vm;
    JNIEnv *env;
    int attached, reading;
    jobject db, cursor;
    jmethodID query, db_close, cursor_close, next, get_type, get_int, get_text, utf8;
    unsigned char *buffer;
} ks_reader;

static int ks_reader_failed(JNIEnv *e) {
    if (!(*e)->ExceptionCheck(e)) return 0;
    (*e)->ExceptionClear(e);
    return 1;
}

static void ks_reader_release(ks_reader *r, jobject *resource, jmethodID close) {
    if (!*resource) return;
    JNIEnv *e = r->env;
    (*e)->CallVoidMethod(e, *resource, close);
    (void)ks_reader_failed(e);
    (*e)->DeleteGlobalRef(e, *resource);
    *resource = NULL;
}

void ks_reader_close(void *reader) {
    ks_reader *r = reader;
    if (!r) return;
    ks_reader_release(r, &r->cursor, r->cursor_close);
    ks_reader_release(r, &r->db, r->db_close);
    if (r->attached) (*r->vm)->DetachCurrentThread(r->vm);
    free(r->buffer);
    free(r);
}

void *ks_reader_open(const char *file) {
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!file || !*file || !activity || !activity->vm) return NULL;
    ks_reader *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    r->vm = activity->vm;
    jint state = (*r->vm)->GetEnv(r->vm, (void **)&r->env, JNI_VERSION_1_6);
    if (state == JNI_EDETACHED && !(*r->vm)->AttachCurrentThread(r->vm, &r->env, NULL))
        r->attached = 1;
    if (!r->env) goto fail;
    JNIEnv *e = r->env;
    if ((*e)->PushLocalFrame(e, 16) < 0) {
        (void)ks_reader_failed(e);
        goto fail;
    }
    jclass db = (*e)->FindClass(e, "android/database/sqlite/SQLiteDatabase");
    if (!db) goto release;
    jclass cur = (*e)->FindClass(e, "android/database/Cursor");
    if (!cur) goto release;
    jclass text = (*e)->FindClass(e, "java/lang/String");
    if (!text) goto release;
    jmethodID open = (*e)->GetStaticMethodID(e, db, "openDatabase",
        "(Ljava/lang/String;Landroid/database/sqlite/SQLiteDatabase$CursorFactory;I)Landroid/database/sqlite/SQLiteDatabase;");
    if (!open) goto release;
#define KS_METHOD(field, owner, name, signature) do { \
        r->field = (*e)->GetMethodID(e, owner, name, signature); \
        if (!r->field) goto release; \
    } while (0)
    KS_METHOD(query, db, "rawQuery", "(Ljava/lang/String;[Ljava/lang/String;)Landroid/database/Cursor;");
    KS_METHOD(db_close, db, "close", "()V");
    KS_METHOD(cursor_close, cur, "close", "()V");
    KS_METHOD(next, cur, "moveToNext", "()Z");
    KS_METHOD(get_type, cur, "getType", "(I)I");
    KS_METHOD(get_int, cur, "getLong", "(I)J");
    KS_METHOD(get_text, cur, "getString", "(I)Ljava/lang/String;");
    // UTF-8 is Android's default charset; JNI's modified UTF-8 would
    // change supplementary code points in names and chat messages.
    KS_METHOD(utf8, text, "getBytes", "()[B");
#undef KS_METHOD
    jmethodID construct = (*e)->GetMethodID(e, text, "<init>", "([B)V");
    if (!construct) goto release;
    size_t n = strlen(file);
    if (n > 32768) goto release;
    jbyteArray bytes = (*e)->NewByteArray(e, (jsize)n);
    if (!bytes) goto release;
    (*e)->SetByteArrayRegion(e, bytes, 0, (jsize)n, (const jbyte *)file);
    if ((*e)->ExceptionCheck(e)) goto release;
    jstring path = (jstring)(*e)->NewObject(e, text, construct, bytes);
    if (!path || (*e)->ExceptionCheck(e)) goto release;
    // OPEN_READONLY | NO_LOCALIZED_COLLATORS. The caller always passes
    // a private copy, even if Android's corruption handler deletes it.
    jobject opened = (*e)->CallStaticObjectMethod(e, db, open, path, NULL, (jint)17);
    if (opened && !(*e)->ExceptionCheck(e)) {
        r->db = (*e)->NewGlobalRef(e, opened);
        if (!r->db) {
            (void)ks_reader_failed(e);
            (*e)->CallVoidMethod(e, opened, r->db_close);
        }
    }
release:
    (void)ks_reader_failed(e);
    (*e)->PopLocalFrame(e, NULL);
    if (r->db) return r;
fail:
    ks_reader_close(r);
    return NULL;
}

int ks_reader_select(void *reader, const char *query) {
    ks_reader *r = reader;
    if (!r || !query || strncmp(query, "select ", 7)) return 0;
    JNIEnv *e = r->env;
    ks_reader_release(r, &r->cursor, r->cursor_close);
    r->reading = 0;
    // SELECT statements are static ASCII schema strings, without user data.
    jstring sql = (*e)->NewStringUTF(e, query);
    if (ks_reader_failed(e) || !sql) return 0;
    jobject cursor = (*e)->CallObjectMethod(e, r->db, r->query, sql, NULL);
    (*e)->DeleteLocalRef(e, sql);
    if (ks_reader_failed(e) || !cursor) return 0;
    r->cursor = (*e)->NewGlobalRef(e, cursor);
    if (ks_reader_failed(e) || !r->cursor) {
        (*e)->CallVoidMethod(e, cursor, r->cursor_close);
        (void)ks_reader_failed(e);
    }
    (*e)->DeleteLocalRef(e, cursor);
    return r->cursor != NULL;
}

int ks_reader_next(void *reader) {
    ks_reader *r = reader;
    if (!r || !r->cursor) return -1;
    JNIEnv *e = r->env;
    jboolean next = (*e)->CallBooleanMethod(e, r->cursor, r->next);
    int failed = ks_reader_failed(e);
    r->reading = !failed && next;
    if (!r->reading) ks_reader_release(r, &r->cursor, r->cursor_close);
    return failed ? -1 : r->reading;
}

static int ks_reader_has(ks_reader *r, int column, int type) {
    if (!r || !r->reading || column < 0) return 0;
    JNIEnv *e = r->env;
    jint result = (*e)->CallIntMethod(e, r->cursor, r->get_type, (jint)column);
    return !ks_reader_failed(e) && result == type;
}

int ks_reader_integer(void *reader, int column, int64_t *value) {
    ks_reader *r = reader;
    if (!value || !ks_reader_has(r, column, 1)) return 0;
    JNIEnv *e = r->env;
    *value = (int64_t)(*e)->CallLongMethod(e, r->cursor, r->get_int, (jint)column);
    return !ks_reader_failed(e);
}

const unsigned char *ks_reader_text(void *reader, int column, int *length) {
    ks_reader *r = reader;
    if (!length || !ks_reader_has(r, column, 3)) return NULL;
    JNIEnv *e = r->env;
    jstring text = (jstring)(*e)->CallObjectMethod(e, r->cursor, r->get_text, (jint)column);
    if (ks_reader_failed(e) || !text) return NULL;
    jbyteArray bytes = (jbyteArray)(*e)->CallObjectMethod(e, text, r->utf8);
    (*e)->DeleteLocalRef(e, text);
    if (ks_reader_failed(e) || !bytes) return NULL;
    jsize size = (*e)->GetArrayLength(e, bytes);
    free(r->buffer);
    r->buffer = malloc((size_t)size + 1);
    if (r->buffer && size)
        (*e)->GetByteArrayRegion(e, bytes, 0, size, (jbyte *)r->buffer);
    (*e)->DeleteLocalRef(e, bytes);
    if (ks_reader_failed(e) || !r->buffer) return NULL;
    *length = size;
    return r->buffer;
}
