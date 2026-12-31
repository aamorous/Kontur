when build.os != "web" {
    @safe extern fun kc_cli_binary(path: int, size: ptr[int]) -> int

    @safe extern fun kc_cli_drop_binary(buffer: int)

    @safe extern fun kc_cli_tmp() -> int

    @safe extern fun kc_cli_environment(key, value: int)

    @safe extern fun kc_cli_scope(open: bool)

    @safe extern fun kc_cli_flush()

    @safe extern fun kc_cli_terminal(open: bool) -> bool

    @safe extern fun kc_cli_result(result, field: int) -> int

    @safe extern fun kc_cli_release(command: int)

    @safe extern fun kc_cli_workdir(root: int) -> int

    @safe extern fun kc_cli_rmdir(path: int)

    @safe extern fun kc_cli_capture(command, prefix: int) -> int

    struct CliProcess {
        code: int
        output, errors: string
    }

    // A process stream can contain NUL. Keep the fast C-string copy for
    // ordinary output, and use the captured byte count for binary data.
    fun cli_stream(result, field: int) -> string {
        data := kc_cli_result(result, field)
        size := kc_cli_result(result, field + 2)
        bytes := tr_text(data)
        if bytes.len < size {
            bytes.reserve(size)
            unsafe {
                for i in bytes.len..size {
                    bytes.push(ptr[u8](data)[i])
                }
            }
        }
        return bytes
    }

    fun cli_capture(command: int, prefix: int = 0) -> CliProcess {
        result := kc_cli_capture(command, prefix)
        kc_cli_release(command)
        return CliProcess{
            code: kc_cli_result(result, 0),
            output: cli_stream(result, 1),
            errors: cli_stream(result, 2)
        }
    }
}
