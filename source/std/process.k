// Child processes. Arguments are passed directly, without a shell.
package process

import "std:strings"
import "std:time"

// A checked identifier, never a native pointer. Zero and closed handles are invalid.
pub distinct Handle: i64

// Spawn immediately. stdout/stderr inherit the parent's streams, or share log.
// Relative cwd and log paths are resolved from the parent's directory.
// output_limit limits files written by the child on POSIX; Windows rejects a
// positive limit explicitly. Browser processes are unsupported.
pub fun start(args: &list[string], cwd: &string = "", log: &string = "", output_limit: int = 0) -> Handle or string {
    if args.len == 0 || args[0] == "" {
        return fail "process.start: expected a nonempty executable"
    }
    if output_limit < 0 {
        return fail "process.start: output_limit must be nonnegative"
    }
    if strings.contains(cwd, "\0") || strings.contains(log, "\0") {
        return fail "process.start: NUL in directory or log path"
    }
    blob: string
    for arg in &args {
        if strings.contains(arg, "\0") {
            return fail "process.start: NUL in argument"
        }
        if arg.len >= 16 * 1024 * 1024 - blob.len {
            return fail "process.start: argument list exceeds 16 MiB"
        }
        blob.push(arg)
        blob.push(u8(0))
    }
    id: i64
    failure: string
    if !k_process_start_result(&blob, cwd, log, output_limit, *id, *failure) {
        return fail failure
    }
    return ok Handle(id)
}

// -1: running, -2: invalid/closed handle, otherwise a cached exit status.
// A signalled POSIX child reports 128 + signal number.
pub fun poll(handle: Handle) -> int {
    return k_process_poll(i64(handle))
}

// A zero timeout waits indefinitely. -1 means timeout, -2 means invalid handle
// or negative/NaN timeout. Timeout does not terminate or close the child.
pub fun wait(handle: Handle, timeout: f64 = 0) -> int {
    if !(timeout >= 0) {
        return -2
    }
    since := time.now()
    for {
        status := poll(handle)
        if status != -1 {
            return status
        }
        if timeout > 0 && time.since(since) >= timeout {
            return -1
        }
        time.sleep(0.01)
    }
}

// Default: terminate the child (its whole group on POSIX). force requests immediate termination;
// checkpoint sends SIGUSR1 on POSIX or CTRL_BREAK on Windows. Invalid ids fail.
// Sending a signal to an already completed, still-open handle succeeds.
pub fun signal(handle: Handle, checkpoint: bool = false, force: bool = false) -> void or string {
    failure: string
    if !k_process_signal_result(i64(handle), force ? 3 : checkpoint ? 1 : 2, *failure) {
        return fail failure
    }
    return ok
}

// Idempotent. A still-running child (and its POSIX group) is killed and reaped.
// Copies of the identifier become invalid too; ids are never recycled.
pub fun close(handle: Handle) {
    k_process_close(i64(handle))
}

@safe extern fun k_process_start_result(args, cwd, log: &string, output_limit: int, out: *i64, failure: *string) -> bool

@safe extern fun k_process_poll(id: i64) -> int

@safe extern fun k_process_signal_result(id: i64, kind: int, failure: *string) -> bool

@safe extern fun k_process_close(id: i64)
