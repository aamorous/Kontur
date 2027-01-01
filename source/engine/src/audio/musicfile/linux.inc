
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

// libsndfile.so.1's public ABI. No compile-time libsndfile dependency.
typedef int64_t Count;
typedef struct SndFile SndFile;
typedef struct {
    Count frames;
    int samplerate, channels, format, sections, seekable;
} SndInfo;
typedef struct {
    void *library;
    SndFile *file;
    SndInfo info;
    SndFile *(*open_fd)(int, int, SndInfo *, int);
    int (*close)(SndFile *);
    Count (*seek)(SndFile *, Count, int);
    Count (*read_frames)(SndFile *, float *, Count);
    const char *(*get_string)(SndFile *, int);
    int (*error)(SndFile *);
} Snd;

static void close_snd(Snd *snd) {
    if (snd->file) snd->close(snd->file);
    if (snd->library) dlclose(snd->library);
}

static int open_snd(Snd *snd, int fd) {
    snd->library = dlopen("libsndfile.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!snd->library) return 0;
    // POSIX specifies dlsym conversions to function pointers.
    snd->open_fd = (SndFile *(*)(int, int, SndInfo *, int))dlsym(snd->library, "sf_open_fd");
    snd->close = (int (*)(SndFile *))dlsym(snd->library, "sf_close");
    snd->seek = (Count (*)(SndFile *, Count, int))dlsym(snd->library, "sf_seek");
    snd->read_frames = (Count (*)(SndFile *, float *, Count))dlsym(snd->library, "sf_readf_float");
    snd->get_string = (const char *(*)(SndFile *, int))dlsym(snd->library, "sf_get_string");
    snd->error = (int (*)(SndFile *))dlsym(snd->library, "sf_error");
    if (!snd->open_fd || !snd->close || !snd->seek || !snd->read_frames || !snd->get_string || !snd->error)
        return 0;

    snd->file = snd->open_fd(fd, 0x10, &snd->info, 0); // SFM_READ, caller keeps fd
    int kind = snd->info.format & 0x0fff0000;
    return snd->file && (kind == 0x010000 || kind == 0x130000 || kind == 0x170000 ||
        kind == 0x200000 || kind == 0x220000 || kind == 0x230000);
    // WAV, WAVEX, FLAC, Ogg (Vorbis/Opus), RF64, MPEG
}

static int64_t frames_at(int64_t us, int rate) {
    return (us / 1000000) * rate + (us % 1000000) * rate / 1000000;
}

static int64_t frames_duration(int64_t frames, int rate) {
    if (frames <= 0 || rate <= 0 || frames / rate > 3153600000LL) return 0;
    return (frames / rate) * 1000000 + (frames % rate) * 1000000 / rate;
}

static float mono(float sample) {
    if (!isfinite(sample)) return 0;
    if (sample > 1) return 1;
    if (sample < -1) return -1;
    return sample;
}

static int snd_info(KmfResult *result, const Snd *snd) {
    result->duration = frames_duration(snd->info.frames, snd->info.samplerate);
    const char *title = snd->get_string(snd->file, 0x01); // SF_STR_TITLE
    if (title) {
        size_t size = strnlen(title, KMF_MAX_TEXT);
        if (size < KMF_MAX_TEXT) {
            return kmf_set_bytes(result, KMF_TITLE, (const unsigned char *)title, (int)size);
        }
    }
    return KMF_OK;
}

static int snd_clip(KmfResult *result, const Snd *snd, int64_t start, int64_t duration) {
    const int rate = snd->info.samplerate;
    const int channels = snd->info.channels;
    if (rate <= 0 || rate > KMF_MAX_RATE || channels < 1 || channels > 32)
        return KMF_LIMIT;
    if (!snd->info.seekable) return KMF_DECODE;
    Count first = frames_at(start, rate);
    if (first >= snd->info.frames) return KMF_OUTSIDE;
    Count frames = frames_at(start + duration, rate) - first;
    if (frames > snd->info.frames - first) frames = snd->info.frames - first;
    if (frames < 1 || frames > KMF_MAX_SAMPLES) return KMF_OUTSIDE;
    if (snd->seek(snd->file, first, SEEK_SET) != first) return KMF_DECODE;

    float *buffer = malloc((size_t)2048 * (size_t)channels * sizeof(float));
    result->samples = malloc((size_t)frames * sizeof(float));
    if (!buffer || !result->samples) {
        free(buffer);
        return KMF_LIMIT;
    }
    int count = 0;
    while (count < frames) {
        Count chunk = frames - count;
        Count got = snd->read_frames(snd->file, buffer, chunk < 2048 ? chunk : 2048);
        if (got <= 0) break;
        for (int i = 0; i < got; ++i) {
            float sum = 0;
            for (int ch = 0; ch < channels; ++ch) sum += buffer[i * channels + ch];
            result->samples[count++] = mono(sum / (float)channels);
        }
    }
    free(buffer);
    if (snd->error(snd->file) || !count) return KMF_DECODE;
    result->rate = rate;
    result->count = count;
    return KMF_OK;
}

static int64_t monotonic_ms(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC, &time)) return 0;
    return (int64_t)time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

// Run an installed media tool with argv, a read-only inherited input file,
// bounded stdout and a deadline. The supplied file name never reaches argv.
static int capture(int fd, char *const argv[], unsigned char *out, size_t capacity, size_t *used) {
    *used = 0;
    int pipe_fds[2];
    if (pipe2(pipe_fds, O_CLOEXEC)) return KMF_UNAVAILABLE;
    posix_spawn_file_actions_t actions;
    int error = posix_spawn_file_actions_init(&actions);
    pid_t child = 0;
    if (!error) {
        error = posix_spawn_file_actions_adddup2(&actions, fd, 3);
        if (!error) error = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
        if (!error) error = posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
        if (!error) error = posix_spawn_file_actions_adddup2(&actions, pipe_fds[1], STDOUT_FILENO);
        if (!error) error = posix_spawnp(&child, argv[0], &actions, NULL, argv, environ);
        posix_spawn_file_actions_destroy(&actions);
    }
    close(pipe_fds[1]);
    if (error) {
        close(pipe_fds[0]);
        return KMF_UNAVAILABLE;
    }

    int result = KMF_OK;
    int64_t deadline = monotonic_ms() + 20000;
    struct pollfd monitor = {pipe_fds[0], POLLIN, 0};
    for (;;) {
        int64_t remaining = deadline - monotonic_ms();
        if (remaining <= 0) { result = KMF_DECODE; break; }
        int ready = poll(&monitor, 1, (int)remaining);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) { result = KMF_DECODE; break; }
        unsigned char excess;
        ssize_t count = read(pipe_fds[0], *used == capacity ? &excess : out + *used,
            *used == capacity ? 1 : capacity - *used);
        if (count == 0) break;
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { result = KMF_DECODE; break; }
        if (*used == capacity) { result = KMF_LIMIT; break; }
        *used += (size_t)count;
    }
    close(pipe_fds[0]);

    int child_status = 0;
    for (;;) {
        pid_t reaped = waitpid(child, &child_status, WNOHANG);
        if (reaped == child) break;
        if (reaped < 0 && errno == EINTR) continue;
        if (reaped < 0) return KMF_DECODE;
        if (result != KMF_OK || monotonic_ms() >= deadline) {
            kill(child, SIGKILL);
            while (waitpid(child, &child_status, 0) < 0 && errno == EINTR) {}
            return result == KMF_OK ? KMF_DECODE : result;
        }
        struct timespec delay = {0, 10000000};
        nanosleep(&delay, NULL);
    }
    if (result == KMF_OK && (!WIFEXITED(child_status) || WEXITSTATUS(child_status) != 0))
        return KMF_DECODE;
    return result;
}

#define MEDIA_OPTIONS "-v", "error", "-max_alloc", "67108864", \
    "-protocol_whitelist", "file", "-format_whitelist", "aac,flac,mov,mp3,ogg,wav", \
    "-probesize", "1048576", "-analyzeduration", "5000000"
#define MEDIA_INPUT "-i", "/proc/self/fd/3"

static int64_t decimal_us(const char *value) {
    int64_t whole = 0;
    if (*value < '0' || *value > '9') return 0;
    while (*value >= '0' && *value <= '9') {
        whole = whole * 10 + (*value++ - '0');
        if (whole > 3153600000LL) return 0;
    }
    int64_t fraction = 0;
    if (*value == '.') {
        ++value;
        for (int places = 100000; places && *value >= '0' && *value <= '9'; places /= 10)
            fraction += places * (*value++ - '0');
    }
    return whole * 1000000 + fraction;
}

static int probe(int fd, int64_t *duration) {
    char *command[] = {"ffprobe", MEDIA_OPTIONS, "-select_streams", "a:0",
        "-read_intervals", "%+#8", "-show_entries",
        "stream=codec_type,codec_tag_string,duration:packet_side_data=side_data_type:format=duration",
        "-of", "default", MEDIA_INPUT, NULL};
    unsigned char out[16384];
    size_t used;
    int result = capture(fd, command, out, sizeof(out) - 1, &used);
    if (result != KMF_OK) return result;
    out[used] = 0;
    char *text = (char *)out;
    if (!strstr(text, "codec_type=audio\n")) return KMF_NO_AUDIO;
    if (strstr(text, "codec_tag_string=enca\n") || strstr(text, "side_data_type=Encryption info"))
        return KMF_PROTECTED;
    char *stream = strstr(text, "[STREAM]\n");
    char *time = stream ? strstr(stream, "duration=") : NULL;
    *duration = time ? decimal_us(time + 9) : 0;
    if (!*duration) {
        char *format = strstr(text, "[FORMAT]\n");
        time = format ? strstr(format, "duration=") : NULL;
        if (time) *duration = decimal_us(time + 9);
    }
    return KMF_OK;
}

static int ff_info(KmfResult *result, int fd) {
    int status = probe(fd, &result->duration);
    if (status != KMF_OK) return status;
    char *command[] = {"ffprobe", MEDIA_OPTIONS, "-show_entries", "format_tags=title",
        "-of", "default=nw=1:nk=1", MEDIA_INPUT, NULL};
    unsigned char out[KMF_MAX_TEXT];
    size_t used;
    if (capture(fd, command, out, sizeof(out), &used) == KMF_OK) {
        while (used && (out[used - 1] == '\n' || out[used - 1] == '\r')) --used;
        if (used) return kmf_set_bytes(result, KMF_TITLE, out, (int)used);
    }
    return KMF_OK;
}

static void time_arg(char *buffer, size_t limit, int64_t time) {
    snprintf(buffer, limit, "%lld.%06lld", (long long)(time / 1000000), (long long)(time % 1000000));
}

static int ff_clip(KmfResult *result, int fd, int64_t start, int64_t duration) {
    int64_t file_duration;
    int status = probe(fd, &file_duration);
    if (status != KMF_OK) return status;
    if (file_duration > 0 && start >= file_duration) return KMF_OUTSIDE;
    char first[32], span[32];
    time_arg(first, sizeof(first), start);
    time_arg(span, sizeof(span), duration);
    char *command[] = {"ffmpeg", MEDIA_OPTIONS, "-nostdin", "-xerror", "-ss", first, MEDIA_INPUT,
        "-map", "0:a:0", "-vn", "-sn", "-dn", "-t", span,
        "-ac", "1", "-ar", "48000", "-c:a", "pcm_f32le", "-f", "f32le", "pipe:1", NULL};
    // At most one extra sample for FFmpeg's rounding at the range boundary.
    const size_t capacity = ((size_t)frames_at(duration, 48000) + 1) * sizeof(float);
    result->samples = malloc(capacity);
    if (!result->samples) return KMF_LIMIT;
    size_t used;
    status = capture(fd, command, (unsigned char *)result->samples, capacity, &used);
    if (status != KMF_OK) return status;
    if (!used) return KMF_OUTSIDE;
    if (used % sizeof(float)) return KMF_DECODE;
    result->rate = 48000;
    result->count = (int)(used / sizeof(float));
    unsigned char *bytes = (unsigned char *)result->samples;
    for (int i = 0; i < result->count; ++i) {
        const unsigned char *p = bytes + 4 * i;
        uint32_t value = (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
        float sample;
        memcpy(&sample, &value, sizeof(sample));
        result->samples[i] = mono(sample);
    }
    return KMF_OK;
}

static int ff_cover(KmfResult *result, int fd) {
    int64_t ignored;
    int status = probe(fd, &ignored);
    if (status == KMF_UNAVAILABLE) return KMF_OK;
    if (status != KMF_OK) return status;
    char *probe_art[] = {"ffprobe", MEDIA_OPTIONS, "-select_streams", "v",
        "-show_entries", "stream=index:stream_disposition=attached_pic",
        "-of", "csv=p=0", MEDIA_INPUT, NULL};
    unsigned char output[4096];
    size_t used;
    status = capture(fd, probe_art, output, sizeof(output) - 1, &used);
    if (status == KMF_UNAVAILABLE) return KMF_OK;
    if (status != KMF_OK) return status;
    output[used] = 0;
    char *line = (char *)output;
    int index = -1;
    while (*line) {
        char *end;
        long value = strtol(line, &end, 10);
        if (end > line && value >= 0 && value <= 10000 && !strncmp(end, ",1", 2) &&
            (end[2] == '\n' || end[2] == '\0')) { index = (int)value; break; }
        line = strchr(line, '\n');
        if (!line) break;
        ++line;
    }
    if (index < 0) return KMF_OK;
    char stream[32];
    snprintf(stream, sizeof(stream), "0:%d", index);
    char *extract[] = {"ffmpeg", MEDIA_OPTIONS, "-nostdin", "-max_pixels", "16777216", MEDIA_INPUT, "-map", stream,
        "-frames:v", "1", "-vf", "scale=512:512:force_original_aspect_ratio=decrease",
        "-c:v", "png", "-threads", "1", "-f", "image2pipe", "pipe:1", NULL};
    unsigned char *art = malloc(KMF_MAX_ART);
    if (!art) return KMF_LIMIT;
    status = capture(fd, extract, art, KMF_MAX_ART, &used);
    if (status == KMF_OK && used >= 8 && !memcmp(art, "\x89PNG\r\n\x1a\n", 8)) {
        result->bytes[KMF_ART] = (KmfBytes){art, (int)used};
        return KMF_OK;
    }
    free(art);
    return status == KMF_OK ? KMF_DECODE : status;
}

int kmf_platform(KmfResult *result, int operation, const char *location,
        int length, int64_t start, int64_t duration) {
    if (operation == KMF_RELEASE) return KMF_OK;
    if (operation == KMF_PICK || operation == KMF_POLL) return KMF_UNAVAILABLE;
    if (length < 2 || location[0] != '/') return KMF_INVALID;
    char *path = strndup(location, (size_t)length);
    if (!path) return KMF_LIMIT;
    int opened = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    free(path);
    if (opened < 0) return KMF_ACCESS;
    struct stat info;
    if (fstat(opened, &info) || !S_ISREG(info.st_mode)) {
        close(opened);
        return KMF_ACCESS;
    }
    int fd = fcntl(opened, F_DUPFD_CLOEXEC, 4);
    close(opened);
    if (fd < 0) return KMF_ACCESS;

    int status;
    if (operation == KMF_COVER) {
        status = ff_cover(result, fd);
    } else {
        Snd snd = {0};
        int ordinary = open_snd(&snd, fd);
        if (ordinary && operation == KMF_INFO) {
            status = snd_info(result, &snd);
        } else if (ordinary && operation == KMF_CLIP && snd.info.seekable) {
            status = snd_clip(result, &snd, start, duration);
        } else {
            status = operation == KMF_INFO ? ff_info(result, fd) : ff_clip(result, fd, start, duration);
        }
        close_snd(&snd);
    }
    close(fd);
    return status;
}
