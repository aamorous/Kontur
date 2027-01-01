package desktop

import "std:build"
import "std:os"
import "std:time"
import "std:strings"

@test fun process_streams_exit_and_pty() -> void or string {
    when build.os == "linux" {
        child := spawn({"/bin/sh", "-c", "read value; printf 'out:%s' \"$value\"; printf 'problem' >&2; exit 7"})?
        defer close(*child)
        write(child, "hello\n")?
        out: string
        errors: string
        start := time.now()
        for time.since(start) < 4 {
            out.push(read(child))
            errors.push(read(child, true))
            if status(child) >= 0 {
                out.push(read(child))
                errors.push(read(child, true))
                break
            }
            time.sleep(0.005)
        }
        assert(status(child) == 7)
        assert(out == "out:hello")
        assert(errors == "problem")
        pty := spawn({"/bin/sh", "-c", "test -t 0 && printf '\\033[31mPTY'; sleep 10"}, "", true, 80, 24)?
        resize(pty, 100, 30)
        start = time.now()
        data: string
        for time.since(start) < 2 {
            data.push(read(pty))
            if strings.contains(&data, "PTY") {
                break
            }
            time.sleep(0.005)
        }
        assert(strings.contains(&data, "\x1b[31mPTY"))
        close(*pty)
        assert(pty.id == 0)
    }
    return ok
}

when build.os == "linux" {
    @test fun missing_working_directory_prevents_command_execution() -> void or string {
        base := os.env("TMPDIR") or "/tmp"
        missing := os.path_join(&base, "kontur-missing-cwd-{time.now()}")
        child := spawn({"/bin/sh", "-c", "echo executed"}, &missing)?
        defer close(*child)
        code := status(child)
        for _ in 0..200 {
            if code != -1 {
                break
            }
            time.sleep(0.01)
            code = status(child)
        }
        assert(code == 126 && read(child) == "")
        return ok
    }
}
