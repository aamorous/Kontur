// Use the same USB HID scan codes as the Odin version of engine:input.
package input

pub enum Key i32 {
    A = 4
    B
    C
    D
    E
    F
    G
    H
    I
    J
    K
    L
    M
    N
    O
    P
    Q
    R
    S
    T
    U
    V
    W
    X
    Y
    Z
    N1
    N2
    N3
    N4
    N5
    N6
    N7
    N8
    N9
    N0
    Enter = 40
    Escape = 41
    Backspace = 42
    Tab = 43
    Space = 44
    Period = 55
    F1 = 58
    F2
    F3
    F4
    F5
    F6
    F7
    F8
    F9
    F10
    F11
    F12
    Insert = 73
    Home = 74
    PageUp = 75
    Delete = 76
    End = 77
    PageDown = 78
    Right = 79
    Left = 80
    Down = 81
    Up = 82
    LeftCtrl = 224
    LeftShift = 225
    LeftAlt = 226
    RightCtrl = 228
    RightShift = 229
    RightAlt = 230
}

pub fun from_window(raw: int) -> int {
    if raw >= 65 && raw <= 90 {
        return 4 + raw - 65
    }
    if raw >= 49 && raw <= 57 {
        return 30 + raw - 49
    }
    if raw >= 290 && raw <= 301 {
        return 58 + raw - 290
    }
    switch raw {
    case 45:
        return 45
    case 61:
        return 46
    case 91:
        return 47
    case 93:
        return 48
    case 92:
        return 49
    case 59:
        return 51
    case 39:
        return 52
    case 96:
        return 53
    case 44:
        return 54
    case 46:
        return 55
    case 47:
        return 56
    case 48:
        return 39
    case 257, 335:
        return 40
    case 256:
        return 41
    case 259:
        return 42
    case 258:
        return 43
    case 32:
        return 44
    case 260:
        return 73
    case 268:
        return 74
    case 266:
        return 75
    case 261:
        return 76
    case 269:
        return 77
    case 267:
        return 78
    case 262:
        return 79
    case 263:
        return 80
    case 264:
        return 81
    case 265:
        return 82
    case 341:
        return 224
    case 340:
        return 225
    case 342:
        return 226
    case 345:
        return 228
    case 344:
        return 229
    case 346:
        return 230
    }
    return 0
}

pub fun held[T: has keys](s: &T, key: &Key) -> bool {
    return s.keys[int(key)].down
}

pub fun pressed[T: has keys](s: &T, key: &Key) -> bool {
    return s.keys[int(key)].pressed
}

pub fun released[T: has keys](s: &T, key: &Key) -> bool {
    return s.keys[int(key)].released
}

pub fun axis[T: has keys](s: &T, negative: &Key, positive: &Key) -> f32 {
    return (held(s, positive) ? f32(1) : f32(0)) - (held(s, negative) ? f32(1) : f32(0))
}

// Modifier at KeyDown remains available even if its KeyUp preceded this frame.
pub fun control_for[T: has keys](s: &T, key: &Key) -> bool {
    b := s.keys[int(key)]
    return b.captured ? b.control : b.control || s.keys[int(Key.LeftCtrl)].down || s.keys[int(Key.RightCtrl)].down
}

pub fun shift_for[T: has keys](s: &T, key: &Key) -> bool {
    b := s.keys[int(key)]
    return b.captured ? b.shift : b.shift || s.keys[int(Key.LeftShift)].down || s.keys[int(Key.RightShift)].down
}
