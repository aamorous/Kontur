package midi

import "std:binary"
import "std:math"
import "std:strings"

const end_track = "\x00\xff\x2f\x00"

fun test_header(tracks: int = 1, division: int = 120) -> string {
    data := "MThd".clone()
    binary.write_u32_be(*data, 6)
    binary.write_u16_be(*data, tracks == 1 ? u16(0) : u16(1))
    binary.write_u16_be(*data, u16(tracks))
    binary.write_u16_be(*data, u16(division))
    return data
}

fun append_track(out: *string, messages: &string) {
    out.push("MTrk")
    binary.write_u32_be(*out, u32(messages.len))
    out.push(messages)
}

fun single(messages: &string, division: int = 120) -> string {
    data := test_header(division: division)
    append_track(*data, messages)
    return data
}

fun close_seconds(a, b: f64) -> bool = math.abs(a - b) < 0.0000001

fun rejected(data: &string) -> bool {
    switch decode(data) {
    case ok:
        return false
    case fail:
        return true
    }
}

@test fun notation_metadata_follows_the_shared_track_clock() -> void or string {
    data := test_header(2)
    append_track(*data, "\x00\xff\x58\x04\x04\x02\x18\x08\x00\xff\x59\x02\xfe\x01\x78\xff\x51\x03\x0f\x42\x40\x78\xff\x2f\x00")
    append_track(*data, "\x00\xff\x58\x04\x03\x03\x18\x08\x78\xff\x59\x02\x03\x00\x00\xff\x58\x04\x06\x03\x18\x08\x78\xff\x2f\x00")
    s := decode(&data)?
    assert(s.meters.len == 2 && s.meters[0].numerator == 3 && s.meters[0].denominator == 8)
    assert(s.meters[1].tick == 120 && s.meters[1].numerator == 6)
    assert(s.signatures.len == 2 && s.signatures[0].fifths == -2 && s.signatures[0].minor)
    assert(s.signatures[1].fifths == 3 && !s.signatures[1].minor)
    assert(quarters_at_tick(&s, 120) == 1 && quarters_at(&s, 0.5) == 1)
    assert(time_at_quarter(&s, 1.25) == 0.75 && quarters_at(&s, 1.5) == 2)
    return ok
}

@test fun malformed_notation_is_ignored_and_smpte_tempo_changes_round_trip() -> void or string {
    s := decode(single("\x00\xff\x58\x04\x06\xff\x18\x08\x00\xff\x59\x02\xf0\x00\x64\xff\x51\x03\x0f\x42\x40\x64\xff\x2f\x00", 0xe728))?
    assert(s.meters.len == 0 && s.signatures.len == 0)
    assert(close_seconds(quarters_at_tick(&s, 200), 0.3))
    assert(close_seconds(time_at_quarter(&s, 0.3), 0.2))
    assert(close_seconds(quarters_at(&s, 0.05), 0.1))
    return ok
}

@test fun a_pedal_separates_string_release_from_key_release() -> void or string {
    // Two note-ons on the same key with one interleaved key on channel 2.
    data := "\x00\xc0\x19\x00\xb0\x40\x7f\x00\x90\x3c\x38\x1e\x3c\x41".clone()
    data.push("\x00\x91\x3c\x60\x1e\x90\x3c\x00\x1e\x81\x3c\x00")
    data.push("\x1e\x80\x3c\x20\x78\xb0\x40\x00")
    data.push(end_track)
    s := decode(single(&data))?
    assert(s.ppq == 120 && s.tracks == 1 && s.notes.len == 3)
    assert(s.tempos.len == 1 && s.tempos[0].micros == 500000)
    assert(s.notes[0].pitch == 60 && s.notes[0].program == 25 && s.notes[0].velocity == 56)
    assert(s.notes[0].up == 0.25 && s.notes[0].end == 1)
    assert(s.notes[1].tick == 30 && s.notes[1].start == 0.125 && s.notes[1].velocity == 65)
    assert(s.notes[1].up == 0.5 && s.notes[1].end == 1)
    assert(s.notes[2].up == 0.375 && s.notes[2].end == 0.375)
    assert(s.notes[2].program == 0 && s.notes[2].channel == 1)
    assert(s.duration == 1)
    return ok
}

@test fun tempo_changes_match_notes_across_tracks_and_at_the_same_tick() -> void or string {
    data := test_header(2)
    data.push("JUNK\x00\x00\x00\x02\x00\x00")
    append_track(*data, "\x00\x90\x40\x42\x81\x70\x40\x00\x00\xff\x2f\x00")
    // The second event at tick 120 replaces the one at that tick.
    append_track(*data, "\x78\xff\x51\x03\x0b\x71\xb0\x00\xff\x51\x03\x0f\x42\x40\x00\x92\x37\x5a\x81\x70\xff\x2f\x00")
    s := decode(&data)?
    assert(s.tempos.len == 2 && s.tempos[1].micros == 1000000)
    assert(s.tempos[1].tick == 120 && s.tempos[1].at == 0.5)
    assert(s.notes.len == 2 && s.notes[0].end == 1.5)
    assert(s.notes[1].track == 1 && s.notes[1].start == 0.5)
    assert(s.duration == 2.5 && s.notes[1].up == s.duration && s.notes[1].end == s.duration)
    return ok
}

@test fun instant_silence_differs_from_all_notes_off() -> void or string {
    data := "\x00\xb4\x40\x7f\x00\x94\x37\x58\x1e\xb4\x7b\x00".clone()
    data.push("\x1e\x94\x38\x58\x1e\xb4\x78\x00")
    data.push("\x1e\x94\x39\x58\x1e\x39\x00\x1e\xb4\x79\x00")
    data.push(end_track)
    s := decode(single(&data))?
    assert(s.notes.len == 3)
    assert(s.notes[0].up == 0.125 && s.notes[0].end == 0.375)
    assert(s.notes[1].up == 0.375 && s.notes[1].end == 0.375)
    assert(s.notes[2].up == 0.625 && s.notes[2].end == 0.75)
    return ok
}

@test fun smpte_time_ignores_tempo_and_handles_drop_frames() -> void or string {
    body := "\x00\xff\x51\x03\x0f\x42\x40\x00\x90\x40\x52\x92\x60\x80\x40\x00\x00\xff\x2f\x00"
    a := decode(single(body, 0xe250))?
    b := decode(single(body, 0xe350))?
    assert(a.ppq == 0 && a.ticks_per_second == 2400)
    assert(a.duration == 1 && a.notes[0].end == 1)
    assert(close_seconds(b.duration, 1.001) && close_seconds(b.notes[0].end, 1.001))
    assert(rejected(single(body, 0xe450)) && rejected(single(body, 0xe300)))
    return ok
}

@test fun unknown_metadata_and_synth_messages_are_skipped() -> void or string {
    body := "\x00\xff\x01\x04\xff\x7f\x00\x80\x00\xf0\x03\x01\x02\xf7".clone()
    body.push("\x00\xf7\x02\x02\x03\x00\xa1\x45\x20\x00\xd1\x38\x00\x20")
    body.push("\x00\xe1\x00\x40\x00\xc1\x1b\x00\x1c\x00\x91\x42\x64\x01\x42\x00")
    body.push(end_track)
    s := decode(single(&body))?
    assert(s.notes.len == 1 && s.notes[0].program == 28)
    assert(s.notes[0].pitch == 66 && s.notes[0].velocity == 100)
    return ok
}

@test fun reject_malformed_files_without_reading_the_next_track() {
    input := single("\x00\x90\x40\x47\x81\x70\x40\x00\x00\xff\x2f\x00")
    for i in 0..input.len {
        assert(rejected(input[0..i]))
    }
    invalid := string[12]{
        "\x00\x90\x40\x78", "\x00\x90\x40", "\x80\x80\x80\x80\x00\xff\x2f\x00",
        "\x00\x3c\x3c\x00\xff\x2f\x00", "\x00\xf3\x01\x00\xff\x2f\x00",
        "\x00\x90\x3c\xfa\x00\xff\x2f\x00", "\x00\xff\x51\x03\x00\x00\x00\x00\xff\x2f\x00",
        "\x00\xff\x51\x02\x00\x01\x00\xff\x2f\x00",
        "\x00\x90\x3c\x20\x00\xff\x01\x00\x00\x3c\x00\x00\xff\x2f\x00",
        "\x00\xf7\x7f\x00\xff\x2f\x00", "\x00\xff\x2f\x01\x00", "\x00\xff\x01\x80"
    }
    for body in &invalid {
        assert(rejected(single(body)))
    }
    cross := test_header(2)
    append_track(*cross, "\x00\x90\x40")
    append_track(*cross, end_track)
    assert(rejected(&cross))
    assert(rejected("MThd\xff\xff\xff\xff"))
    assert(rejected("MThd\x00\x00\x00\x06\x00\x02\x00\x01\x00\x78"))
    assert(rejected(single(end_track, 0)))
    assert(rejected(test_header(513)))
    assert(rejected(single("\xff\xff\xff\x7f\xff\x2f\x00", 1)))
    assert(rejected(strings.repeat("x", max_file + 1)))
}

@test fun strings_with_different_bends_and_pitch_ranges_stay_independent() -> void or string {
    data := "\x00\xe0\x7f\x7f\x00\xe1\x00\x00".clone()
    data.push("\x3c\xb0\x65\x00\x00\x64\x00\x00\x06\x0c\x00\x26\x32")
    data.push("\x3c\xb0\x63\x00\x00\x06\x01\x00\xe0\x00\x20")
    data.push("\x3c\xb1\x79\x00\x3c\xe0\x00\x40")
    data.push(end_track)
    s := decode(single(&data))?
    assert(s.curves[0].points.len == 4 && s.curves[1].points.len == 2)
    assert(shift(&s, 0, -1) == 0 && shift(&s, 17, 1) == 0)
    assert(shift(&s, 0, 0) == 2 && shift(&s, 1, 0) == -2)
    assert(shift(&s, 0, 0.25) == 12.5 && shift(&s, 1, 0.25) == -2)
    assert(shift(&s, 0, 0.5) == -6.25 && shift(&s, 1, 0.5) == -2)
    assert(shift(&s, 0, 0.75) == -6.25 && shift(&s, 1, 0.75) == 0)
    assert(shift(&s, 0, 1) == 0 && shift(&s, 0, 0.24) == 2)
    return ok
}

@test fun two_ports_can_share_notes_programs_and_controllers_without_cross_talk() -> void or string {
    data := test_header(2)
    append_track(*data, "\x00\xc1\x19\x00\xff\x21\x01\x02\x00\xe1\x00\x00\x00\x91\x40\x60\x78\x41\x00\x78\x40\x00\x00\xff\x2f\x00")
    append_track(*data, "\x00\xff\x21\x01\x01\x00\xc1\x01\x3c\x91\x40\x62\x3c\x41\x00\x00\xb1\x78\x00\x00\xff\x2f\x00")
    s := decode(&data)?
    assert(s.notes.len == 2 && s.notes[0].port == 2 && s.notes[1].port == 1)
    assert(s.notes[0].channel == 1 && s.notes[1].channel == 1)
    assert(s.notes[0].program == 25 && s.notes[1].program == 1)
    assert(s.notes[0].up == 1 && s.notes[1].up == 0.5)
    assert(shift(&s, 1, 0.4, 2) == -2 && shift(&s, 1, 0.4, 1) == 0)
    assert(shift(&s, 1, 0.4, 128) == 0 && shift(&s, 1, 0.4, -1) == 0)
    assert(rejected(single("\x00\xff\x21\x00\x00\xff\x2f\x00")))
    assert(rejected(single("\x00\xff\x21\x01\x80\x00\xff\x2f\x00")))
    return ok
}

@test fun keep_names_in_track_order_even_when_labels_are_missing_or_not_utf8() -> void or string {
    data := test_header(5)
    append_track(*data, "\x00\xff\x03\x09String 1\x00\x00\xff\x2f\x00")
    append_track(*data, end_track)
    append_track(*data, "\x00\xff\x03\x03\xff\xfe\x04\x00\xff\x2f\x00")
    append_track(*data, "\x00\xff\x03\x03A\x00B\x00\xff\x2f\x00")
    append_track(*data, "\x00\xff\x03\x06Бас\x00\xff\x2f\x00")
    s := decode(&data)?
    assert(s.names.len == 5 && s.names[0] == "String 1")
    assert(s.names[1] == "" && s.names[2] == "" && s.names[3] == "")
    assert(s.names[4] == "Бас")
    return ok
}
