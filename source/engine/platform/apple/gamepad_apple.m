// gamepad_apple.m — gamepads on macOS and iOS through Apple's GameController
// framework (gamepad_apple.odin reads them once a frame). Its "extended
// gamepad" profile is the same Xbox-style layout as ours, and Apple maps
// each pad (Xbox, PlayStation, MFi ...) onto it itself. Linked into
// libvendor.a on macOS and into the app by `build ios`.
#import <GameController/GameController.h>
#include <stdint.h>
#include <string.h>

// Up to `count` pads: ids[i] (a pointer, 0 = none), 22 floats each in out
// (15 buttons in Gamepad_Button order, then the 6 axes, Y down), and the
// name in names[i * name_size].
void gamepad_apple_poll(uintptr_t *ids, float *out, char *names, int count, int name_size) {
    memset(ids, 0, sizeof(uintptr_t) * count);
    memset(out, 0, sizeof(float) * 22 * count);
    memset(names, 0, (size_t)name_size * count);
    int i = 0;
    for (GCController *c in [GCController controllers]) {
        GCExtendedGamepad *g = c.extendedGamepad;
        if (!g || i >= count)
            continue;
        ids[i] = (uintptr_t)(__bridge void *)c;
        float *f = out + i * 22;
        f[0] = g.buttonA.pressed;
        f[1] = g.buttonB.pressed;
        f[2] = g.buttonX.pressed;
        f[3] = g.buttonY.pressed;
        if (@available(macOS 10.15, iOS 13.0, *)) {
            f[4] = g.buttonOptions.pressed;
            f[6] = g.buttonMenu.pressed;
        }
        if (@available(macOS 11.0, iOS 14.0, *))
            f[5] = g.buttonHome.pressed;
        if (@available(macOS 10.14.1, iOS 12.1, *)) {
            f[7] = g.leftThumbstickButton.pressed;
            f[8] = g.rightThumbstickButton.pressed;
        }
        f[9] = g.leftShoulder.pressed;
        f[10] = g.rightShoulder.pressed;
        f[11] = g.dpad.up.pressed;
        f[12] = g.dpad.down.pressed;
        f[13] = g.dpad.left.pressed;
        f[14] = g.dpad.right.pressed;
        f[15] = g.leftThumbstick.xAxis.value;
        f[16] = -g.leftThumbstick.yAxis.value; // GameController's Y points up
        f[17] = g.rightThumbstick.xAxis.value;
        f[18] = -g.rightThumbstick.yAxis.value;
        f[19] = g.leftTrigger.value;
        f[20] = g.rightTrigger.value;
        const char *name = c.vendorName ? c.vendorName.UTF8String : "Gamepad";
        strncpy(names + i * name_size, name, name_size - 1);
        i++;
    }
}
