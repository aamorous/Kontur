package webaudio

// Closed handles own no browser objects; drop is a no-op and queries report Invalid.
pub fun closed_context() -> Context {
    return {}
}

pub fun closed_sound() -> Sound {
    return {}
}

pub fun closed_voice() -> Voice {
    return {}
}
