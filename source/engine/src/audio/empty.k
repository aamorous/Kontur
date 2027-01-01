package audio

// A closed mixer owns no device or PCM storage; close and state queries are safe.
pub fun closed_mixer() -> Mixer {
    return {}
}
