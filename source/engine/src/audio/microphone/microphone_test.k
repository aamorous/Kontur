package microphone

import "lifecycle"
import "std:os"

@test fun closed_handles_are_inert() {
    c: Capture
    buf: i16[8192]
    assert(!valid(c))
    assert((read(c, *buf) or -1) == -1)
    close(*c)
    close(*c)
    lifecycle.notify(true)
    switch open() {
    case ok:
        assert(false)
    case fail:
    }
    lifecycle.notify(false)
}

// Never ask for a physical microphone in unit tests. The integration pass
// explicitly opts in and supplies an isolated ALSA null PCM configuration.
@test fun simulated_capture_lifecycle() {
    when build.os == "linux" {
        if (os.env("KENGINE_TEST_NULL_INPUT") or "") != "1" {
            return
        }
        c := open() or Capture{}
        assert(valid(c) && c.rate == 48000)
        assert(!valid(open() or Capture{}))
        buf: i16[8192]
        assert((read(c, *buf) or -1) > 0)
        lifecycle.notify(true)
        assert(!valid(c))
        lifecycle.notify(false)
        reopened := open() or Capture{}
        assert(!valid(c) && valid(reopened))
        close(*c)
        assert(valid(reopened))
        close(*reopened)
        assert(!valid(reopened))
    }
}
