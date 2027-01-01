package pcm

import ka "./decode.h"

pub struct PCM {
    pub samples: list[f32]
    pub channels, rate: int
}

// Binary tags have byte offsets, not UTF-8 boundaries. Do not create a string
// slice whose next size byte may look like a continuation byte in dev mode.
fun tag(data: &string, at: int, expected: &string) -> bool {
    for i in 0..4 {
        if data[at + i] != expected[i] {
            return false
        }
    }
    return true
}

file fun little16(data: &string, at: int) -> int {
    return int(data[at]) | int(data[at + 1]) << 8
}

file fun little32(data: &string, at: int) -> int {
    return little16(data, at) | little16(data, at + 2) << 16
}

file fun wav(data: &string, max_samples, prefix_frames: int) -> PCM or string {
    if data.len < 12 || !tag(data, 0, "RIFF") || !tag(data, 8, "WAVE") {
        return fail "audio.decode: не WAV"
    }
    end := little32(data, 4) + 8
    if end < 12 || end > data.len {
        return fail "audio.decode: обрезан RIFF"
    }
    format, channels, rate, bits, block: int
    body := -1
    length := 0
    have_format := false
    at := 12
    for at + 8 <= end {
        size := little32(data, at + 4)
        start := at + 8
        if size > end - start {
            return fail "audio.decode: обрезан блок WAV"
        }
        if tag(data, at, "fmt ") {
            if have_format || size < 16 {
                return fail "audio.decode: неверный fmt WAV"
            }
            format = little16(data, start)
            channels = little16(data, start + 2)
            rate = little32(data, start + 4)
            block = little16(data, start + 12)
            bits = little16(data, start + 14)
            have_format = true
            if format == 65534 {
                if size < 40 || little16(data, start + 16) < 22 {
                    return fail "audio.decode: обрезан extensible WAV"
                }
                valid := little16(data, start + 18)
                if valid < 1 || valid > bits {
                    return fail "audio.decode: неверная разрядность WAV"
                }
                guid: u8[12] = {0, 0, 16, 0, 128, 0, 0, 170, 0, 56, 155, 113}
                for i in 0..12 {
                    if data[start + 28 + i] != guid[i] {
                        return fail "audio.decode: неизвестный GUID WAV"
                    }
                }
                format = little32(data, start + 24)
            }
        } else if tag(data, at, "data") {
            if body >= 0 {
                return fail "audio.decode: повторный data WAV"
            }
            body = start
            length = size
        }
        at = start + size + (size & 1)
    }
    if !have_format || body < 0 || at != end || channels < 1 || channels > 8 || rate < 1000 || rate > 384000 {
        return fail "audio.decode: неверные блоки или частота WAV"
    }
    if !((format == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32)) || (format == 3 && bits == 32)) {
        return fail "audio.decode: WAV — PCM 8/16/24/32 или float32"
    }
    bytes := bits / 8
    if block != channels * bytes || length < block || length % block != 0 || length / bytes > max_samples {
        return fail "audio.decode: неверный или слишком большой PCM"
    }
    if prefix_frames > 0 && prefix_frames < length / block {
        length = prefix_frames * block
    }
    pcm: PCM = {channels: channels, rate: rate}
    pcm.samples.reserve(length / bytes)
    for i in 0..length / bytes {
        position := body + i * bytes
        value: f32
        if format == 3 {
            unsafe {
                value = ka.f32_bits(u32(little32(data, position)))
            }
        } else if bits == 8 {
            value = f32(int(data[position]) - 128) / 128
        } else if bits == 16 {
            n := little16(data, position)
            if n >= 32768 {
                n -= 65536
            }
            value = f32(n) / 32768
        } else if bits == 24 {
            n := little16(data, position) | int(data[position + 2]) << 16
            if n >= 8388608 {
                n -= 16777216
            }
            value = f32(n) / 8388608
        } else {
            n := little32(data, position)
            if n >= 2147483648 {
                n -= 4294967296
            }
            value = f32(n) / 2147483648
        }
        if !finite(value) {
            return fail "audio.decode: неконечный WAV sample"
        }
        pcm.samples.push(value)
    }
    return ok pcm
}

file fun vorbis(data: &string, max_samples, work_bytes, prefix_frames: int) -> PCM or string {
    unsafe {
        status: i32
        decoder := ka.ogg_open(ptr[void](data), data.len, work_bytes, addr(status))
        if decoder == {} {
            return fail "audio.decode: Vorbis {status}"
        }
        defer ka.ogg_close(decoder)
        pcm: PCM = {channels: int(ka.ogg_channels(decoder)), rate: int(ka.ogg_rate(decoder))}
        frames := int(ka.ogg_frames(decoder))
        if frames < 1 || frames * pcm.channels > max_samples {
            return fail "audio.decode: слишком большой Vorbis PCM"
        }
        reserve := prefix_frames > 0 && prefix_frames < frames ? prefix_frames : frames
        pcm.samples.reserve(reserve * pcm.channels)
        scratch: list[f32]
        scratch.reserve(4096 * pcm.channels)
        for i in 0..4096 * pcm.channels {
            scratch.push(0)
        }
        for {
            request := 4096
            if prefix_frames > 0 {
                left := prefix_frames - pcm.samples.len / pcm.channels
                if left == 0 {
                    break
                }
                if left < request {
                    request = left
                }
            }
            count := int(ka.ogg_read(decoder, addr(scratch[0]), i32(request)))
            if count == 0 {
                if ka.ogg_error(decoder) != 0 {
                    return fail "audio.decode: повреждён Vorbis"
                }
                break
            }
            if count * pcm.channels > max_samples - pcm.samples.len {
                return fail "audio.decode: слишком большой Vorbis PCM"
            }
            for i in 0..count * pcm.channels {
                if !finite(scratch[i]) {
                    return fail "audio.decode: неконечный Vorbis sample"
                }
                pcm.samples.push(scratch[i])
            }
        }
        if pcm.samples.len == 0 {
            return fail "audio.decode: пустой Vorbis"
        }
        return ok pcm
    }
}

// Codec work is bounded independently from the decoded PCM. This result owns
// its samples and can be returned by an ordinary language task. A positive
// prefix_frames stops reading once that many complete frames are available.
// The full declared length still has to fit max_samples. Unread audio is
// not verified, so use the default full decode for asset validation.
pub fun decode(data: &string, max_samples: int = 16777216, work_bytes: int = 4194304, prefix_frames: int = 0) -> PCM or string {
    if data.len < 4 || data.len > 67108864 || max_samples < 1 || max_samples > 268435456 || work_bytes < 65536 || work_bytes > 16777216 || prefix_frames < 0 {
        return fail "audio.decode: неверный размер или бюджет"
    }
    if tag(data, 0, "RIFF") {
        return wav(data, max_samples, prefix_frames)
    }
    if tag(data, 0, "OggS") {
        return vorbis(data, max_samples, work_bytes, prefix_frames)
    }
    return fail "audio.decode: нужны WAV или Ogg Vorbis"
}

file fun finite(value: f32) -> bool {
    return value >= -1e6 && value <= 1e6
}
