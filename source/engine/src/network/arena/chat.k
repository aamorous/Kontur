package arena

import "std:strings"
import "std:math"

pub const TEXT_BYTES = 160
pub const TEXT_LENGTH = 64

pub struct Signal {
    pub kind: int
    pub x, z: f32
    pub text: string
}

// Only short, single-line text. Count code points after validating the
// encoding and reject invisible direction, separator and control characters.
pub fun chat_text(text: &string) -> bool {
    if text.len == 0 || text.len > TEXT_BYTES || !strings.valid_utf8(text) || strings.trim(text).len == 0 {
        return false
    }
    chars := 0
    visible := false
    for code in &text {
        chars += 1
        if chars > TEXT_LENGTH {
            return false
        }
        cp := int(code)
        if cp < 32 || (cp >= 127 && cp < 160) || cp == 173 || cp == 1564 || (cp >= 0x200b && cp <= 0x200f) || (cp >= 0x2028 && cp <= 0x202e) || (cp >= 0x2060 && cp <= 0x206f) || cp == 0xfeff {
            return false
        }
        visible = visible || (cp > 32 && cp != 160 && !(cp >= 0x2000 && cp <= 0x200a) && cp != 0x3000)
    }
    return visible
}

pub fun valid_signal(s: &Signal) -> bool {
    if s.kind == 0 {
        return s.x == 0 && s.z == 0 && chat_text(s.text)
    }
    return s.kind >= 1 && s.kind <= 5 && s.text == "" && math.abs(s.x) <= 32 && math.abs(s.z) <= 32
}
