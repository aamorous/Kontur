// Store callback base activity. The builder generates Main extends Game for
// selected Android SDKs, preserving payment intents and activity results.
package engine;

import android.app.NativeActivity;
import android.content.Intent;

public class Game extends NativeActivity {
    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        Pay.newIntent(intent);
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        Pay.activityResult(this, request, result, data);
    }
}
