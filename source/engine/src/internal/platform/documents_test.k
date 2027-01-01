package platform

@test fun private_staging_file() {
    root := "/data/user/0/test/files"
    assert(staging_file(root, "{root}/melody.wav"))
    assert(staging_file(root, "{root}/рисунок.png"))
    for suffix in &{
        "/", "/.", "/..", "/../other", "/foo.done", "/x\0y", "s/name", "/path\\x"
    } {
        assert(!staging_file(root, "{root}{suffix}"))
    }
    assert(!staging_file(".", "./file"))
}
