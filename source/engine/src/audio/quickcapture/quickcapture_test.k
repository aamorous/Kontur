package quickcapture

import native "./native.h"

@test fun unsupported_platform_stays_idle() {
    when build.os != "android" {
        assert(!available() && !can_add())
        value := poll()
        assert(value.state == State.Idle && value.elapsed == 0 && value.samples.len == 0)
        switch start() {
        case ok:
            assert(false)
        case fail:
        }
        switch add_tile() {
        case ok:
            assert(false)
        case fail:
        }
    }
}

@test fun progress_and_tile_status_are_independent() {
    result: native.KQuickReply = {state: i32(State.Recording), elapsed: 12500, tile: i32(TileStatus.Added)}
    value := snapshot(result)
    assert(value.state == State.Recording && value.elapsed == 12.5)
    assert(value.tile == TileStatus.Added && value.samples.len == 0 && value.error == "")
}

@test fun a_pinned_tile_outlives_the_add_dialog_and_is_independent_of_the_microphone() {
    status: native.KQuickReply = {pinned: 1}
    idle := snapshot(status)
    assert(idle.state == State.Idle && idle.tile == TileStatus.None && idle.pinned)
    status.state = i32(State.Recording)
    status.pinned = 0
    active := snapshot(status)
    assert(active.state == State.Recording && !active.pinned)
}

@test fun checking_the_cache_never_reports_a_microphone_request() {
    result: native.KQuickReply = {state: 5, tile: i32(TileStatus.Added), pinned: 1}
    checking := snapshot(result)
    assert(checking.state == State.Restoring && checking.pinned)
    assert(checking.state != State.Waiting && checking.state != State.Recording)
    assert(checking.samples.len == 0 && checking.error == "")
    assert(checking.tile == TileStatus.Added)
    result.state = 6
    result.elapsed = 30000
    finished := snapshot(result)
    assert(finished.state == State.Finishing && finished.elapsed == 30)
}

@test fun a_result_copies_normalized_mono_samples() {
    pcm: i16[4] = {-32768, -16384, 0, 16384}
    result: native.KQuickReply = {state: i32(State.Result), elapsed: 400, count: 4, rate: 48000}
    unsafe {
        result.samples = addr(pcm[0])
    }
    first := snapshot(result)
    pcm[0] = 0
    assert(first.state == State.Result && first.rate == 48000)
    assert(first.samples.len == 4 && first.samples[0] == -1 && first.samples[1] == -0.5)
    assert(first.samples[2] == 0 && first.samples[3] == 0.5)
}
