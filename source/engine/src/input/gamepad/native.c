#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#include <string.h>
#include <math.h>
static kg_pad kg_pads[4];
static uint32_t kg_generation;

static uint32_t kg_new_id(void) {
    if (kg_generation == UINT32_MAX)
        return 0;
    return ++kg_generation;
}

static void kg_disconnect(int slot) {
    memset(&kg_pads[slot], 0, sizeof(kg_pads[slot]));
}

static void kg_connect(int slot, const char *name) {
    kg_disconnect(slot);
    kg_pads[slot].generation = kg_new_id();
    kg_pads[slot].connected = kg_pads[slot].generation != 0;
    size_t n = 0;
    while (n < 127 && name[n])
        n++;
    memcpy(kg_pads[slot].name, name, n);
}
#if defined(__EMSCRIPTEN__)
#include <emscripten.h>
EM_JS(void,kg_web_begin,(void),{
    let s=Module.konturPads;if(!s)s=Module.konturPads={indices:[-1,-1,-1,-1],names:['','','',''],targets:[0,1,2,3,9,10,-1,-1,4,6,7,8,11,12,13,14,5]};
    const pads=s.pads=navigator.getGamepads?navigator.getGamepads():[];
    for(let i=0;i<4;i++){const p=pads[s.indices[i]];if(!p||!p.connected){s.indices[i]=-1;s.names[i]='';}}
    for(let i=0;i<pads.length;i++){const p=pads[i];if(!p||!p.connected||s.indices.includes(i))continue;const free=s.indices.indexOf(-1);if(free<0)break;s.indices[free]=i;}
});
EM_JS(int,kg_web_read,(int slot,float *state,unsigned char *name),{
    const s=Module.konturPads,p=s.pads[s.indices[slot]];if(!p||!p.connected)return 0;
    const fresh=s.names[slot]!==p.id;s.names[slot]=p.id;stringToUTF8(p.id,name,128);
    const targets=s.targets,base=state>>2;
    for(let i=0;i<21;i++)HEAPF32[base+i]=0;
    for(let i=0;i<17;i++)if(targets[i]>=0)HEAPF32[base+targets[i]]=p.buttons[i]&&p.buttons[i].pressed?1:0;
    for(let i=0;i<4;i++)HEAPF32[base+15+i]=p.axes[i]||0;
    HEAPF32[base+19]=p.buttons[6]?.value||0;HEAPF32[base+20]=p.buttons[7]?.value||0;return fresh?2:1;
});

static void kg_platform_poll(void) {
    kg_web_begin();
    for (int i = 0; i < 4; i++) {
        kg_pad *p = &kg_pads[i];
        int status = kg_web_read(i, p->state, p->name);
        if (!status) {
            kg_disconnect(i);
            continue;
        }
        if (status == 2 || !p->connected)
            p->generation = kg_new_id();
        p->connected = p->generation != 0;
    }
}

static void kg_platform_close(void) {
}
#elif defined(__ANDROID__)
#include <android/input.h>
#include "../../internal/platform/bootstrap.h"
static int kg_devices[4];
static int kg_android_enabled;

static int kg_slot(int device) {
    for (int i = 0; i < 4; i++)
        if (kg_pads[i].connected && kg_devices[i] == device)
            return i;
    for (int i = 0; i < 4; i++)
        if (!kg_pads[i].connected) {
            kg_connect(i, "Android gamepad");
            kg_devices[i] = device;
            return i;
        }
    return -1;
}

static int kg_android_event(const void *raw) {
    if (!kg_android_enabled)
        return 0;
    const AInputEvent *e = (const AInputEvent *)raw;
    int source = AInputEvent_getSource(e);
    if ((source & AINPUT_SOURCE_GAMEPAD) != AINPUT_SOURCE_GAMEPAD && (source & AINPUT_SOURCE_JOYSTICK) != AINPUT_SOURCE_JOYSTICK)
        return 0;
    int type = AInputEvent_getType(e);
    if (type == AINPUT_EVENT_TYPE_KEY) {
        int button = -1;
        switch (AKeyEvent_getKeyCode(e)) {
        case 96:
            button = 0;
            break;
        case 97:
            button = 1;
            break;
        case 99:
            button = 2;
            break;
        case 100:
            button = 3;
            break;
        case 109:
        case 4:
            button = 4;
            break;
        case 110:
            button = 5;
            break;
        case 108:
            button = 6;
            break;
        case 106:
            button = 7;
            break;
        case 107:
            button = 8;
            break;
        case 102:
            button = 9;
            break;
        case 103:
            button = 10;
            break;
        case 19:
            button = 11;
            break;
        case 20:
            button = 12;
            break;
        case 21:
            button = 13;
            break;
        case 22:
            button = 14;
            break;
        case 104:
            button = 19;
            break;
        case 105:
            button = 20;
            break;
        default:
            return 0;
        }
        int slot = kg_slot(AInputEvent_getDeviceId(e)), action = AKeyEvent_getAction(e);
        if (slot >= 0 && action <= 1)
            kg_pads[slot].state[button] = action == 0 ? 1.f : 0.f;
        return 1;
    }
    if (type == AINPUT_EVENT_TYPE_MOTION) {
        int slot = kg_slot(AInputEvent_getDeviceId(e));
        if (slot < 0)
            return 1;
        float *s = kg_pads[slot].state;
        const int axes[4] = {0, 1, 11, 14};
        for (int i = 0; i < 4; i++)
            s[15 + i] = AMotionEvent_getAxisValue(e, axes[i], 0);
        s[19] = fmaxf(AMotionEvent_getAxisValue(e, 17, 0), AMotionEvent_getAxisValue(e, 23, 0));
        s[20] = fmaxf(AMotionEvent_getAxisValue(e, 18, 0), AMotionEvent_getAxisValue(e, 22, 0));
        float x = AMotionEvent_getAxisValue(e, 15, 0), y = AMotionEvent_getAxisValue(e, 16, 0);
        s[11] = y < -.5f;
        s[12] = y > .5f;
        s[13] = x < -.5f;
        s[14] = x > .5f;
        return 1;
    }
    return 0;
}

static int kg_filter_installed;

static void kg_platform_poll(void) {
    if (!kg_filter_installed)
        kg_filter_installed = ke_add_input_filter(kg_android_event);
    kg_android_enabled = kg_filter_installed;
}

static void kg_platform_close(void) {
    kg_android_enabled = 0;
}
#elif defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <xinput.h>
static HMODULE kg_xinput;
static DWORD(WINAPI *kg_get_state)(DWORD, XINPUT_STATE *);
static ULONGLONG kg_retry[4];

static void kg_platform_poll(void) {
    if (!kg_xinput) {
        kg_xinput = LoadLibraryW(L"xinput1_4.dll");
        if (!kg_xinput)
            kg_xinput = LoadLibraryW(L"xinput9_1_0.dll");
        if (kg_xinput) {
            union {
                FARPROC p;
                DWORD(WINAPI *f)
                (DWORD, XINPUT_STATE *);
            } u;

            u.p = GetProcAddress(kg_xinput, "XInputGetState");
            kg_get_state = u.f;
        }
    }
    if (!kg_get_state)
        return;
    ULONGLONG now = GetTickCount64();
    const WORD masks[15] = {0x1000, 0x2000, 0x4000, 0x8000, 0x0020, 0, 0x0010, 0x0040, 0x0080, 0x0100, 0x0200, 1, 2, 4, 8};
    for (int i = 0; i < 4; i++) {
        if (!kg_pads[i].connected && now < kg_retry[i])
            continue;
        XINPUT_STATE state;
        memset(&state, 0, sizeof(state));
        if (kg_get_state((DWORD)i, &state) != ERROR_SUCCESS) {
            kg_disconnect(i);
            kg_retry[i] = now + 1000;
            continue;
        }
        if (!kg_pads[i].connected)
            kg_connect(i, "XInput gamepad");
        float *s = kg_pads[i].state;
        for (int b = 0; b < 15; b++)
            s[b] = (state.Gamepad.wButtons & masks[b]) != 0;
        const SHORT sticks[4] = {state.Gamepad.sThumbLX, state.Gamepad.sThumbLY, state.Gamepad.sThumbRX, state.Gamepad.sThumbRY};
        for (int a = 0; a < 4; a++) {
            float v = fmaxf(sticks[a] / 32767.f, -1.f);
            s[15 + a] = (a & 1) ? -v : v;
        }
        s[19] = state.Gamepad.bLeftTrigger / 255.f;
        s[20] = state.Gamepad.bRightTrigger / 255.f;
    }
}

static void kg_platform_close(void) {
    if (kg_xinput)
        FreeLibrary(kg_xinput);
    kg_xinput = NULL;
    kg_get_state = NULL;
    memset(kg_retry, 0, sizeof(kg_retry));
}
#elif defined(__APPLE__)
void kg_apple_poll(kg_pad pads[4]);

static void kg_platform_poll(void) {
    kg_apple_poll(kg_pads);
    for (int i = 0; i < 4; i++)
        if (kg_pads[i].connected && !kg_pads[i].generation)
            kg_pads[i].generation = kg_new_id();
}

void kg_apple_close(void);

static void kg_platform_close(void) {
    kg_apple_close();
}
#elif defined(__linux__)
#include <linux/input.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <errno.h>
#include <time.h>
#include <stdio.h>
#define KG_KEYS KEY_CNT
#define KG_AXES ABS_CNT
#define KG_NONE 255

static struct kg_evdev {
    int fd, node;
    unsigned char key_index[KG_KEYS], abs_index[KG_AXES], hat_index[4];
    int low[KG_AXES], high[KG_AXES], hat[4][2];
} kg_devices[4];

static double kg_scan_at;

static int kg_bit(const unsigned char *data, int bit) {
    return (data[bit / 8] & (1u << (bit % 8))) != 0;
}

static double kg_now(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t))
        return 0;
    return (double)t.tv_sec + (double)t.tv_nsec * 1e-9;
}

static void kg_axis(int slot, int code, int value) {
    struct kg_evdev *d = &kg_devices[slot];
    int index = d->abs_index[code];
    if (index >= 16)
        return;
    double lo = d->low[code], hi = d->high[code];
    float v = hi > lo ? (float)(((double)value - lo) / (hi - lo) * 2 - 1) : 0;
    kg_pads[slot].axes[index] = fminf(fmaxf(v, -1), 1);
}

static void kg_try_open(int node) {
    int slot = -1;
    for (int i = 0; i < 4; i++)
        if (!kg_pads[i].connected) {
            slot = i;
            break;
        }
    if (slot < 0)
        return;
    char path[64];
    snprintf(path, sizeof(path), "/dev/input/event%d", node);
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0)
        return;
    unsigned char keys[(KG_KEYS + 7) / 8] = {0}, abs[(KG_AXES + 7) / 8] = {0};
    if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) < 0 || ioctl(fd, EVIOCGBIT(EV_ABS, sizeof(abs)), abs) < 0 || !kg_bit(abs, ABS_X) || !kg_bit(abs, ABS_Y)) {
        close(fd);
        return;
    }
    int joystick = 0;
    for (int b = BTN_JOYSTICK; b < 0x140; b++)
        joystick |= kg_bit(keys, b);
    if (!joystick) {
        close(fd);
        return;
    }
    char name[128] = {0};
    if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0)
        strcpy(name, "Linux gamepad");
    kg_connect(slot, name);
    struct kg_evdev *d = &kg_devices[slot];
    memset(d, 0, sizeof(*d));
    d->fd = fd;
    d->node = node;
    memset(d->key_index, KG_NONE, sizeof(d->key_index));
    memset(d->abs_index, KG_NONE, sizeof(d->abs_index));
    memset(d->hat_index, KG_NONE, sizeof(d->hat_index));
    kg_pad *p = &kg_pads[slot];
    p->raw = 1;
    int n = 0;
    for (int code = BTN_JOYSTICK; code < KG_KEYS; code++)
        if (kg_bit(keys, code) && n < 64)
            d->key_index[code] = (unsigned char)n++;
    for (int code = 0; code < BTN_JOYSTICK; code++)
        if (kg_bit(keys, code) && n < 64)
            d->key_index[code] = (unsigned char)n++;
    unsigned char down[(KG_KEYS + 7) / 8] = {0};
    if (ioctl(fd, EVIOCGKEY(sizeof(down)), down) >= 0)
        for (int code = 0; code < KG_KEYS; code++)
            if (d->key_index[code] != KG_NONE)
                p->buttons[d->key_index[code]] = (unsigned char)kg_bit(down, code);
    n = 0;
    for (int code = 0; code < KG_AXES; code++)
        if (kg_bit(abs, code) && (code < ABS_HAT0X || code > ABS_HAT3Y) && n < 16) {
            struct input_absinfo info;
            memset(&info, 0, sizeof(info));
            if (ioctl(fd, EVIOCGABS(code), &info) < 0)
                continue;
            d->abs_index[code] = (unsigned char)n++;
            d->low[code] = info.minimum;
            d->high[code] = info.maximum;
            kg_axis(slot, code, info.value);
        }
    n = 0;
    for (int h = 0; h < 4; h++)
        if (kg_bit(abs, ABS_HAT0X + h * 2) || kg_bit(abs, ABS_HAT0Y + h * 2)) {
            d->hat_index[h] = (unsigned char)n++;
            for (int axis = 0; axis < 2; axis++) {
                struct input_absinfo info;
                memset(&info, 0, sizeof(info));
                if (ioctl(fd, EVIOCGABS(ABS_HAT0X + h * 2 + axis), &info) >= 0)
                    d->hat[h][axis] = info.value;
            }
        }
    struct input_id id;
    memset(&id, 0, sizeof(id));
    ioctl(fd, EVIOCGID, &id);
    const uint16_t ids[8] = {id.bustype, 0, id.vendor, 0, id.product, 0, id.version, 0};
    for (int i = 0; i < 8; i++)
        snprintf((char *)p->guid + i * 4, 5, "%02x%02x", ids[i] & 255, ids[i] >> 8);
}

static void kg_default(int slot) {
    struct kg_evdev *d = &kg_devices[slot];
    kg_pad *p = &kg_pads[slot];
    const int codes[15] = {0x130, 0x131, 0x134, 0x133, 0x13a, 0x13c, 0x13b, 0x13d, 0x13e, 0x136, 0x137, 0x220, 0x221, 0x222, 0x223};
    for (int i = 0; i < 15; i++) {
        int k = d->key_index[codes[i]];
        p->state[i] = k < 64 ? p->buttons[k] : 0;
    }
    const int axes[6] = {ABS_X, ABS_Y, ABS_RX, ABS_RY, ABS_Z, ABS_RZ};
    for (int i = 0; i < 6; i++) {
        int a = d->abs_index[axes[i]];
        float v = a < 16 ? p->axes[a] : 0;
        if (i >= 4) {
            if (a < 16)
                v = (v + 1) * .5f;
            else {
                int b = d->key_index[i == 4 ? BTN_TL2 : BTN_TR2];
                v = b < 64 ? p->buttons[b] : 0;
            }
        }
        p->state[15 + i] = v;
    }
    for (int h = 0; h < 4; h++)
        if (d->hat_index[h] < 4) {
            int x = d->hat[h][0], y = d->hat[h][1];
            p->hats[d->hat_index[h]] = (unsigned char)((y < 0 ? 1 : 0) | (x > 0 ? 2 : 0) | (y > 0 ? 4 : 0) | (x < 0 ? 8 : 0));
        }
    if (d->hat_index[0] < 4) {
        int h = p->hats[d->hat_index[0]];
        p->state[11] = (h & 1) != 0;
        p->state[12] = (h & 4) != 0;
        p->state[13] = (h & 8) != 0;
        p->state[14] = (h & 2) != 0;
    }
}

static void kg_platform_poll(void) {
    double now = kg_now();
    if (now >= kg_scan_at) {
        kg_scan_at = now + 2;
        for (int node = 0; node < 128; node++) {
            int taken = 0;
            for (int i = 0; i < 4; i++)
                taken |= kg_pads[i].connected && kg_devices[i].node == node;
            if (!taken)
                kg_try_open(node);
        }
    }
    for (int slot = 0; slot < 4; slot++) {
        if (!kg_pads[slot].connected)
            continue;
        struct kg_evdev *d = &kg_devices[slot];
        // Bounded work even if an input producer never stops writing.
        for (int batch = 0; batch < 16; batch++) {
            struct input_event events[64];
            ssize_t n = read(d->fd, events, sizeof(events));
            if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
                break;
            if (n < 0 && errno == EINTR)
                continue;
            if (n <= 0) {
                close(d->fd);
                kg_disconnect(slot);
                break;
            }
            for (size_t e = 0; e < (size_t)n / sizeof(events[0]); e++) {
                int code = events[e].code, value = events[e].value;
                if (events[e].type == EV_KEY && code < KG_KEYS && d->key_index[code] < 64)
                    kg_pads[slot].buttons[d->key_index[code]] = (unsigned char)(value != 0);
                else if (events[e].type == EV_ABS && code >= ABS_HAT0X && code <= ABS_HAT3Y)
                    d->hat[(code - ABS_HAT0X) / 2][(code - ABS_HAT0X) % 2] = value;
                else if (events[e].type == EV_ABS && code < KG_AXES)
                    kg_axis(slot, code, value);
                else if (events[e].type == EV_SYN && code == SYN_DROPPED) { /* Discard stale state; next scan reconnects and reads current state. */
                    close(d->fd);
                    kg_disconnect(slot);
                    break;
                }
            }
            if (!kg_pads[slot].connected)
                break;
        }
        if (kg_pads[slot].connected)
            kg_default(slot);
    }
}

static void kg_platform_close(void) {
    for (int i = 0; i < 4; i++)
        if (kg_pads[i].connected)
            close(kg_devices[i].fd);
    memset(kg_devices, 0, sizeof(kg_devices));
    kg_scan_at = 0;
}
#else
static void kg_platform_poll(void) {
}

static void kg_platform_close(void) {
}
#endif
void kg_pad_poll(void) {
    kg_platform_poll();
}

void kg_pad_read(int slot, kg_pad *out) {
    if (slot >= 0 && slot < 4)
        *out = kg_pads[slot];
    else
        memset(out, 0, sizeof(*out));
}

void kg_pad_close(void) {
    kg_platform_close();
    memset(kg_pads, 0, sizeof(kg_pads));
}
