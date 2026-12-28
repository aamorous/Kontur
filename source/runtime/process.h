/* std:process OS backend. Public validation, waiting and policy live in process.k.
 * This header is emitted after runtime/k.h and has no engine dependencies. */
#ifndef KONTUR_RUNTIME_PROCESS_H
#define KONTUR_RUNTIME_PROCESS_H

#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static K_UNUSED bool k_process_fail(k_String *failure, const char *message) {
    *failure = k_String_from(k_str_from_c((const u8 *)message));
    return false;
}

#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
static K_UNUSED bool k_process_start_result(k_str args, k_str cwd, k_str log, k_int limit, i64 *out, k_String *failure) {
    (void)args;
    (void)cwd;
    (void)log;
    (void)limit;
    *out = 0;
    return k_process_fail(failure, "process.start: child processes are unsupported in a browser");
}

static K_UNUSED k_int k_process_poll(i64 id) {
    (void)id;
    return -2;
}

static K_UNUSED bool k_process_signal_result(i64 id, k_int kind, k_String *failure) {
    (void)id;
    (void)kind;
    return k_process_fail(failure, "process.signal: child processes are unsupported in a browser");
}

static K_UNUSED void k_process_close(i64 id) {
    (void)id;
}
#else

#ifdef _WIN32
#include <windows.h>
static SRWLOCK k_process_mutex = SRWLOCK_INIT;
#define K_PROCESS_LOCK() AcquireSRWLockExclusive(&k_process_mutex)
#define K_PROCESS_UNLOCK() ReleaseSRWLockExclusive(&k_process_mutex)
#else
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
static pthread_mutex_t k_process_mutex = PTHREAD_MUTEX_INITIALIZER;
#define K_PROCESS_LOCK() pthread_mutex_lock(&k_process_mutex)
#define K_PROCESS_UNLOCK() pthread_mutex_unlock(&k_process_mutex)
#endif

typedef struct k_ProcessChild {
    struct k_ProcessChild *next;
    i64 id;
    k_int status;
#ifdef _WIN32
    HANDLE process;
    DWORD group;
#else
    pid_t pid;
#endif
} k_ProcessChild;

static k_ProcessChild *k_process_children;
static i64 k_process_next;

static k_ProcessChild *k_process_find(i64 id) {
    if (id <= 0)
        return NULL;
    for (k_ProcessChild *child = k_process_children; child; child = child->next)
        if (child->id == id)
            return child;
    return NULL;
}

static bool k_process_os_error(k_String *failure, const char *operation, int code) {
    char message[320];
#ifdef _WIN32
    snprintf(message, sizeof message, "process.%s: Windows error %lu", operation, (unsigned long)(unsigned int)code);
#else
    snprintf(message, sizeof message, "process.%s: %s", operation, strerror(code));
#endif
    return k_process_fail(failure, message);
}

static char *k_process_copy(k_str text) {
    if (text.len < 0 || (uint64_t)text.len > SIZE_MAX - 1)
        return NULL;
    char *copy = malloc((size_t)text.len + 1);
    if (!copy)
        return NULL;
    if (text.len)
        memcpy(copy, text.ptr, (size_t)text.len);
    copy[text.len] = 0;
    return copy;
}

#ifdef _WIN32
static wchar_t *k_process_wide(const char *text) {
    int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, NULL, 0);
    if (!size)
        return NULL;
    wchar_t *result = calloc((size_t)size, sizeof *result);
    if (result && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, result, size)) {
        free(result);
        return NULL;
    }
    return result;
}

/* Windows CRT argv quoting: double trailing backslashes and those before quotes. */
static void k_process_quote(char *line, size_t *used, const char *arg) {
    line[(*used)++] = '"';
    for (const char *p = arg;;) {
        size_t slashes = 0;
        while (*p == '\\') {
            slashes++;
            p++;
        }
        size_t count = slashes * (!*p || *p == '"' ? 2 : 1);
        while (count--)
            line[(*used)++] = '\\';
        if (!*p)
            break;
        if (*p == '"')
            line[(*used)++] = '\\';
        line[(*used)++] = *p++;
    }
    line[(*used)++] = '"';
    line[(*used)++] = ' ';
    line[*used] = 0;
}
#else
/* Handshake descriptors must not collide with redirected stdin/stdout/stderr. */
static int k_process_pipe(int descriptors[2]) {
    if (pipe(descriptors))
        return -1;
    for (int i = 0; i < 2; i++) {
        if (descriptors[i] < 3) {
            int duplicate = fcntl(descriptors[i], F_DUPFD, 3);
            if (duplicate < 0)
                goto failed;
            close(descriptors[i]);
            descriptors[i] = duplicate;
        }
        if (fcntl(descriptors[i], F_SETFD, FD_CLOEXEC) < 0)
            goto failed;
    }
    return 0;
failed:;
    int saved = errno;
    close(descriptors[0]);
    close(descriptors[1]);
    errno = saved;
    return -1;
}
#endif

static K_UNUSED bool k_process_start_result(k_str args, k_str cwd, k_str log, k_int output_limit, i64 *out, k_String *failure) {
    *out = 0;
    if (args.len < 2 || args.len > 16 * 1024 * 1024 || !args.ptr || args.ptr[args.len - 1] != 0 || args.ptr[0] == 0 || output_limit < 0)
        return k_process_fail(failure, "process.start: invalid arguments or output limit");
    if ((cwd.len && memchr(cwd.ptr, 0, (size_t)cwd.len)) || (log.len && memchr(log.ptr, 0, (size_t)log.len)))
        return k_process_fail(failure, "process.start: NUL in directory or log path");
#ifdef _WIN32
    if (output_limit)
        return k_process_fail(failure, "process.start: output_limit is unsupported on Windows");
#else
    if (output_limit && ((uint64_t)(rlim_t)output_limit != (uint64_t)output_limit || (rlim_t)output_limit == RLIM_INFINITY))
        return k_process_fail(failure, "process.start: output_limit is not representable on this platform");
#endif
    char *arguments = k_process_copy(args), *directory = k_process_copy(cwd), *log_path = k_process_copy(log);
    k_ProcessChild *child = calloc(1, sizeof *child);
    if (!arguments || !directory || !log_path || !child) {
        free(arguments);
        free(directory);
        free(log_path);
        free(child);
        return k_process_fail(failure, "process.start: allocation failed");
    }
    child->status = -1;
    int error = 0;
    K_PROCESS_LOCK();
    if (k_process_next == INT64_MAX) {
        K_PROCESS_UNLOCK();
        free(arguments);
        free(directory);
        free(log_path);
        free(child);
        return k_process_fail(failure, "process.start: handle space exhausted");
    }
#ifdef _WIN32
    char *line = calloc((size_t)args.len * 3 + 1, 1);
    if (!line) {
        error = ERROR_NOT_ENOUGH_MEMORY;
        goto failed;
    }
    size_t used = 0;
    for (size_t i = 0; i < (size_t)args.len; i += strlen(arguments + i) + 1)
        k_process_quote(line, &used, arguments + i);
    wchar_t *command = k_process_wide(line), *working = k_process_wide(directory), *path = k_process_wide(log_path);
    free(line);
    if (!command || !working || !path) {
        error = (int)GetLastError();
        if (!error)
            error = ERROR_NOT_ENOUGH_MEMORY;
        free(command);
        free(working);
        free(path);
        goto failed;
    }
    HANDLE output = INVALID_HANDLE_VALUE;
    if (*log_path) {
        SECURITY_ATTRIBUTES security = {sizeof security, NULL, TRUE};
        output = CreateFileW(path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &security, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (output == INVALID_HANDLE_VALUE) {
            error = (int)GetLastError();
            free(command);
            free(working);
            free(path);
            goto failed;
        }
    }
    STARTUPINFOW startup;
    memset(&startup, 0, sizeof startup);
    startup.cb = sizeof startup;
    startup.dwFlags = STARTF_USESTDHANDLES;
    startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    startup.hStdOutput = output == INVALID_HANDLE_VALUE ? GetStdHandle(STD_OUTPUT_HANDLE) : output;
    startup.hStdError = output == INVALID_HANDLE_VALUE ? GetStdHandle(STD_ERROR_HANDLE) : output;
    PROCESS_INFORMATION info;
    BOOL launched = CreateProcessW(NULL, command, NULL, NULL, TRUE, CREATE_NEW_PROCESS_GROUP, NULL, *directory ? working : NULL, &startup, &info);
    error = launched ? 0 : (int)GetLastError();
    free(command);
    free(working);
    free(path);
    if (output != INVALID_HANDLE_VALUE)
        CloseHandle(output);
    if (!launched)
        goto failed;
    child->process = info.hProcess;
    child->group = info.dwProcessId;
    CloseHandle(info.hThread);
#else
    size_t count = 0;
    for (size_t i = 0; i < (size_t)args.len; i += strlen(arguments + i) + 1)
        count++;
    char **argv = calloc(count + 1, sizeof *argv);
    if (!argv) {
        error = ENOMEM;
        goto failed;
    }
    size_t at = 0;
    for (size_t i = 0; i < (size_t)args.len; i += strlen(arguments + i) + 1)
        argv[at++] = arguments + i;
    int handshake[2];
    if (k_process_pipe(handshake)) {
        error = errno;
        free(argv);
        goto failed;
    }
    int output = -1;
    if (*log_path) {
        output = open(log_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (output >= 0 && output < 3) {
            int duplicate = fcntl(output, F_DUPFD, 3);
            int saved = errno;
            close(output);
            output = duplicate;
            errno = saved;
        }
        if (output < 0 || fcntl(output, F_SETFD, FD_CLOEXEC) < 0) {
            error = errno;
            if (output >= 0)
                close(output);
            close(handshake[0]);
            close(handshake[1]);
            free(argv);
            goto failed;
        }
    }
    child->pid = fork();
    if (child->pid == 0) {
        close(handshake[0]);
        if (setpgid(0, 0))
            goto child_error;
        if (output_limit) {
            struct rlimit limit = {(rlim_t)output_limit, (rlim_t)output_limit};
            if (setrlimit(RLIMIT_FSIZE, &limit))
                goto child_error;
        }
        if (*directory && chdir(directory))
            goto child_error;
        if (output >= 0) {
            if (dup2(output, STDOUT_FILENO) < 0 || dup2(output, STDERR_FILENO) < 0)
                goto child_error;
            close(output);
        }
        execvp(argv[0], argv);
    child_error:;
        int cause = errno;
        ssize_t sent;
        do {
            sent = write(handshake[1], &cause, sizeof cause);
        } while (sent < 0 && errno == EINTR);
        _exit(127);
    }
    error = errno;
    if (output >= 0)
        close(output);
    free(argv);
    close(handshake[1]);
    if (child->pid < 0) {
        close(handshake[0]);
        goto failed;
    }
    int cause = 0;
    size_t received = 0;
    while (received < sizeof cause) {
        ssize_t n = read(handshake[0], (char *)&cause + received, sizeof cause - received);
        if (n < 0 && errno == EINTR)
            continue;
        if (n < 0) {
            cause = errno;
            received = sizeof cause;
            break;
        }
        if (!n)
            break;
        received += (size_t)n;
    }
    close(handshake[0]);
    if (received) {
        if (received != sizeof cause)
            cause = EIO;
        kill(-child->pid, SIGKILL);
        kill(child->pid, SIGKILL);
        while (waitpid(child->pid, NULL, 0) < 0 && errno == EINTR) {
        }
        error = cause;
        goto failed;
    }
#endif
    child->id = ++k_process_next;
    child->next = k_process_children;
    k_process_children = child;
    *out = child->id;
    K_PROCESS_UNLOCK();
    free(arguments);
    free(directory);
    free(log_path);
    return true;
failed:
    K_PROCESS_UNLOCK();
    free(arguments);
    free(directory);
    free(log_path);
    free(child);
    return k_process_os_error(failure, "start", error);
}

/* Caller holds the registry lock. Completed status is stable across polls. */
static k_int k_process_poll_child(k_ProcessChild *child) {
    if (child->status >= 0)
        return child->status;
#ifdef _WIN32
    DWORD ready = WaitForSingleObject(child->process, 0), status = 1;
    if (ready == WAIT_TIMEOUT)
        return -1;
    if (ready != WAIT_OBJECT_0 || !GetExitCodeProcess(child->process, &status))
        status = 1;
    child->status = (k_int)status;
#else
    int status = 0;
    pid_t found = waitpid(child->pid, &status, WNOHANG);
    if (!found || (found < 0 && errno == EINTR))
        return -1;
    child->status = found < 0 ? 1 : WIFEXITED(status) ? WEXITSTATUS(status)
                                                      : 128 + WTERMSIG(status);
#endif
    return child->status;
}

static K_UNUSED k_int k_process_poll(i64 id) {
    K_PROCESS_LOCK();
    k_ProcessChild *child = k_process_find(id);
    k_int status = child ? k_process_poll_child(child) : -2;
    K_PROCESS_UNLOCK();
    return status;
}

static K_UNUSED bool k_process_signal_result(i64 id, k_int kind, k_String *failure) {
    K_PROCESS_LOCK();
    k_ProcessChild *child = k_process_find(id);
    if (!child || kind < 1 || kind > 3) {
        K_PROCESS_UNLOCK();
        return k_process_fail(failure, "process.signal: invalid handle or signal kind");
    }
    int error = 0;
    if (k_process_poll_child(child) == -1) {
#ifdef _WIN32
        BOOL sent = kind == 1 ? GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, child->group) : TerminateProcess(child->process, 130);
        if (!sent)
            error = (int)GetLastError();
#else
        if (kill(kind == 1 ? child->pid : -child->pid, kind == 1 ? SIGUSR1 : kind == 3 ? SIGKILL
                                                                                       : SIGTERM) &&
            errno != ESRCH)
            error = errno;
#endif
    }
    K_PROCESS_UNLOCK();
    return error ? k_process_os_error(failure, "signal", error) : true;
}

static K_UNUSED void k_process_close(i64 id) {
    K_PROCESS_LOCK();
    k_ProcessChild **at = &k_process_children;
    while (*at && (*at)->id != id)
        at = &(*at)->next;
    if (!*at) {
        K_PROCESS_UNLOCK();
        return;
    }
    k_ProcessChild *child = *at;
    *at = child->next;
    if (k_process_poll_child(child) == -1) {
#ifdef _WIN32
        TerminateProcess(child->process, 130);
        WaitForSingleObject(child->process, INFINITE);
#else
        kill(-child->pid, SIGKILL);
        kill(child->pid, SIGKILL);
        while (waitpid(child->pid, NULL, 0) < 0 && errno == EINTR) {
        }
#endif
    }
#ifdef _WIN32
    CloseHandle(child->process);
#endif
    free(child);
    K_PROCESS_UNLOCK();
}

#undef K_PROCESS_LOCK
#undef K_PROCESS_UNLOCK
#endif /* !__EMSCRIPTEN__ */
#endif /* KONTUR_RUNTIME_PROCESS_H */
