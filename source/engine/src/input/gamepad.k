package input

// Xbox/SDL layout, Y points down. Triggers are axes in [0,1].
pub enum PadButton {
    A
    B
    X
    Y
    Back
    Guide
    Start
    LeftStick
    RightStick
    LeftShoulder
    RightShoulder
    Up
    Down
    Left
    Right
}

pub enum PadAxis {
    LeftX
    LeftY
    RightX
    RightY
    LeftTrigger
    RightTrigger
}

pub struct Gamepad {
    pub connected: bool
    pub id: u32
    pub name: u8[128]
    pub name_len: int
    pub buttons: Button[15]
    pub axes: f32[6]
}

pub fun pad_name(pad: &Gamepad) -> string {
    out: string
    out.reserve(pad.name_len)
    for byte in &pad.name[0..pad.name_len] {
        out.push(byte)
    }
    return out
}

pub fun pad_held(pad: &Gamepad, button: &PadButton) -> bool {
    return pad.buttons[int(button)].down
}

pub fun pad_pressed(pad: &Gamepad, button: &PadButton) -> bool {
    return pad.buttons[int(button)].pressed
}

pub fun pad_released(pad: &Gamepad, button: &PadButton) -> bool {
    return pad.buttons[int(button)].released
}

pub fun pad_axis(pad: &Gamepad, axis: &PadAxis, deadzone: f32 = 0.15) -> f32 {
    if !pad.connected || !(deadzone >= 0 && deadzone < 1) {
        return 0
    }
    value := pad.axes[int(axis)]
    magnitude := value < 0 ? -value : value
    if magnitude <= deadzone {
        return 0
    }
    return (value < 0 ? f32(-1) : f32(1)) * (magnitude - deadzone) / (1 - deadzone)
}
