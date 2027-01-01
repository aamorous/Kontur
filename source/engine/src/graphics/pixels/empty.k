package pixels

pub fun empty_store() -> Store {
    return {}
}

// Noise seeds itself with zero on first use unless noise_seed was called explicitly.
pub fun empty_noise() -> Noise {
    return {}
}
