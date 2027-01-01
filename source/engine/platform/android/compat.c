// compat.c — what Odin's core:thread calls that Android's C library
// (bionic) doesn't have: thread cancellation, which Android never had. The
// engine never cancels a thread, so these only have to exist.
int pthread_setcancelstate(int state, int *old) {
    if (old)
        *old = 0;
    (void)state;
    return 0;
}

int pthread_setcanceltype(int type, int *old) {
    if (old)
        *old = 0;
    (void)type;
    return 0;
}
