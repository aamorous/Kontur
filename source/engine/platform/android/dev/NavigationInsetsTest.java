package engine;

/** Run on the host with the launcher classes and Android SDK jar on the classpath. */
public final class NavigationInsetsTest {
    private NavigationInsetsTest() {}

    public static void main(String[] args) {
        // Android 10, three-button navigation. The first child dispatch
        // lacks the 90px bottom inset; the actual IME arrives later.
        assert Device.legacyKeyboardBottom(90, 0, 90) == 0;
        assert Device.legacyKeyboardBottom(90, 90, 90) == 0;
        assert Device.legacyKeyboardBottom(492, 0, 90) == 492;
        assert Device.legacyKeyboardBottom(492, 90, 90) == 492;
        assert Device.legacyKeyboardBottom(90, 90, 0) == 0;
        assert Device.legacyKeyboardBottom(0, 0, 0) == 0;
        assert Device.legacyKeyboardBottom(74, 0, 0) == 74;
        assert Device.legacyKeyboardBottom(38, 36, 36) == 38;
        // A hidden row of three controls can still appear in both touch sources.
        for (int height : new int[]{48, 72, 96, 126, 144}) {
            assert Device.navigationBottom(0, height, height, height, false) == 0;
            assert Device.navigationBottom(height, height, height, height, false) == height;
            assert Device.navigationBottom(0, height, height, height, true) == height;
            assert Device.navigationBottom(0, height, 0, height, true) == height;
            assert Device.navigationBottom(0, height, 0, 0, false) == 0;
            assert Device.navigationBottom(height, height, 0, 0, false) == height;
        }
        // A gesture handle, a partial transition or an unknown obstruction must survive.
        assert Device.navigationBottom(0, 36, 36, 0, false) == 36;
        assert Device.navigationBottom(0, 36, 54, 0, false) == 54;
        assert Device.navigationBottom(0, 72, 80, 72, false) == 80;
        assert Device.navigationBottom(0, 72, 24, 72, false) == 24;
        assert Device.navigationBottom(12, 72, 72, 72, false) == 72;
        assert Device.navigationBottom(0, 0, 26, 0, false) == 26;
        assert Device.navigationBottom(0, 0, 0, 0, false) == 0;
        Device.NavigationReserve row = new Device.NavigationReserve();
        row.apply(480, 854, new float[]{34, 0, 67, 0});
        float[] missing = {34, 0, 0, 0};
        row.apply(480, 854, missing);
        assert missing[0] == 34 && missing[2] == 67;
        row.apply(480, 854, new float[]{34, 0, 24, 0});
        missing[2] = 0;
        row.apply(480, 854, missing);
        assert missing[2] == 24;
        float[] rotated = {0, 0, 0, 0};
        row.apply(854, 480, rotated);
        assert rotated[2] == 0;
        row.apply(854, 480, new float[]{0, 67, 0, 0});
        row.apply(854, 480, rotated);
        assert rotated[1] == 67 && rotated[2] == 0;
        float[] resized = {0, 0, 0, 0};
        row.apply(610, 480, resized);
        assert resized[1] == 0 && resized[2] == 0;
        System.out.println("Android navigation insets passed");
    }
}
