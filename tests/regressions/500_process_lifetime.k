// не для: web
import (
    "std:process"
    "std:os"
)

when build.os == "linux" {
    fun start_worker() -> process.Handle or string {
        child := process.start({"/bin/sleep", "30"})?
        return ok child
    }

    @test fun process_is_reaped_with_last_handle() -> void or string {
        children := "/proc/thread-self/children"
        if !os.exists(children) {
            return ok
        }
        before := os.read_file(children)?
        {
            pending: list[process.Handle]
            {
                handle := start_worker()?
                pending.push(handle)
                assert(handle == pending[0])
            }
            assert(process.poll(pending[0]) == -1)
            assert(os.read_file(children)? != before)
        }
        assert(os.read_file(children)? == before)
        return ok
    }

    @test fun early_process_close_invalidates_all_copies() -> void or string {
        child := process.start({"/bin/true"})?
        other := child
        assert(process.wait(other, 3.0) == 0)
        process.close(child)
        assert(process.poll(other) == -2)
        process.close(other)
        return ok
    }
}
