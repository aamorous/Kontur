package pay

when build.os == "ios" {
    @c("flag", "-fblocks", "-framework", "Foundation", "-framework", "StoreKit")
}

pub fun empty_context() -> Context {
    return {}
}
