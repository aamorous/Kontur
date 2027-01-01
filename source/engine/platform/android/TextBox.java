// TextBox.java — typing on Android. A NativeActivity has no text input of
// its own (the window layer shows no keyboard there, and a keyboard's letters that
// aren't on a key — Cyrillic, emoji, a corrected word — never reach native
// code as key events). So an invisible EditText of Android's own takes the
// typing, the way a browser's <input> does for the web build (engine.js),
// and the game asks it each frame what changed: "from character P, N went
// and this came in; the caret is at C" (jni.c, engine_android_text_take).
// Built into classes.dex by `build android` (javac + d8).
package engine;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.res.TypedArray;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.SystemClock;
import android.text.Editable;
import android.text.InputFilter;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.ActionMode;
import android.view.ContextThemeWrapper;
import android.view.KeyEvent;
import android.view.Menu;
import android.view.MenuItem;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputConnectionWrapper;
import android.view.inputmethod.InputMethodManager;
import android.view.inputmethod.TextAttribute;
import android.widget.EditText;
import java.nio.charset.StandardCharsets;

public final class TextBox {
    public interface DeleteSelectionHandler {
        boolean deleteSelection();
    }

    /** Let a rich editor handle commands that would otherwise operate on
     * the plain backing field. Return false for normal Android behaviour. */
    public interface TextActionHandler {
        boolean textAction(int action);
    }

    private static native void nativeChanged();
    private static volatile boolean callbacksEnabled = true;
    private static void changed() {
        if (callbacksEnabled)
            nativeChanged();
    }
    // Shared with the game's thread (JNI): what the field holds now, and
    // what the game was last told. Characters are code points.
    private static String value = "";
    private static int caret = 0, anchor = 0; // the selection: anchor..caret
    private static String sent = "";
    private static int sentCaret = 0, sentAnchor = 0;
    private static int enter = 0;
    private static boolean closed = false;
    private static int pendingHostEdits = 0;
    private static int keyboard = 0; // window pixels the on-screen keyboard covers at the bottom
    private static boolean keyboardVisible;
    private static final long KEYBOARD_REQUEST_TIMEOUT_MS = 1500;
    private static long keyboardRequestedUntil;
    private static volatile boolean relay;
    private static volatile int relayEpoch;
    private static final StringBuilder forwarded = new StringBuilder();

    private static Field field; // the UI thread's
    private static ActionMode menu; // Copy / Paste over the game's selected text (the UI thread's)
    private static final Rect menuAt = new Rect(); // where, in the field's coordinates

    private static final class Field extends EditText {
        private boolean codeInput;
        private boolean plainMultiline;
        private boolean sensitive;
        private boolean movingKeyboard, sawKeyboard, awaitingKeyboardOwner;
        private long keyboardOwnerAfter;
        private WindowInsets keyboardTarget;
        private int batchDepth;
        private boolean snapshotPosted;
        private boolean restartPosted;
        private int selectionRevision;
        private int editorStart = -1, editorEnd = -1;
        private String composing = "";
        private int connectionEpoch;

        Field(Context c) {
            super(c);
        }

        // Text hit testing and caret placement belong to the game. Scrolling this
        // invisible widget into view must never move the game's selection.
        @Override
        public boolean moveCursorToVisibleOffset() {
            return false;
        }

        // This transparent field backs a fixed native surface. Android can
        // pan the input coordinates to its off-screen caret when the IME
        // closes, even though the rendered content has never moved.
        @Override
        public void getFocusedRect(Rect out) {
            getDrawingRect(out);
        }

        @Override
        public boolean requestRectangleOnScreen(Rect rectangle, boolean immediate) {
            return false;
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            return false;
        }

        boolean managesSelection() {
            return codeInput || plainMultiline && getContext() instanceof TextActionHandler;
        }

        void placeEditorSelection(int start, int end) {
            editorStart = managesSelection() ? start : -1;
            editorEnd = managesSelection() ? end : -1;
            setSelection(start, end);
        }

        boolean editorSelectionPinned() {
            return managesSelection() && editorStart >= 0;
        }

        private void restoreEditorSelection() {
            if (editorSelectionPinned() && (getSelectionStart() != editorStart || getSelectionEnd() != editorEnd))
                setSelection(editorStart, editorEnd);
        }

        private void beginEditorInputAction() {
            if (editorSelectionPinned()) {
                restoreEditorSelection();
                BaseInputConnection.removeComposingSpans(getText());
                editorStart = editorEnd = -1;
            }
        }

        @Override
        protected void onFocusChanged(boolean focused, int direction, Rect previous) {
            int start = managesSelection() && focused ? getSelectionStart() : -1;
            int end = managesSelection() && focused ? getSelectionEnd() : -1;
            super.onFocusChanged(focused, direction, previous);
            if (managesSelection() && focused && start >= 0 && end >= 0)
                setSelection(start, end);
        }

        void refreshEditorConnection() {
            if (restartPosted)
                return;
            restartPosted = true;
            post(() -> {
                restartPosted = false;
                if (this == field && managesSelection() && hasFocus()) {
                    InputMethodManager imm = (InputMethodManager)getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
                    if (imm != null)
                        imm.restartInput(this);
                }
            });
        }

        private boolean insertNewline() {
            Editable text = getText();
            int start = getSelectionStart(), end = getSelectionEnd();
            if (text == null || start < 0 || end < 0)
                return false;
            int left = Math.min(start, end), right = Math.max(start, end);
            int remaining = text.length() - (right - left);
            beginBatchEdit();
            try {
                BaseInputConnection.removeComposingSpans(text);
                text.replace(left, right, "\n"); // The filters add indentation and enforce the byte limit.
                setSelection(left + text.length() - remaining);
            } finally {
                endBatchEdit();
            }
            return true;
        }

        @Override
        public boolean onKeyDown(int code, KeyEvent event) {
            if ((code == KeyEvent.KEYCODE_DEL || code == KeyEvent.KEYCODE_FORWARD_DEL) &&
                event.hasNoModifiers() && deleteSelection()) return true;
            // NativeActivity forwards keys directly into this field. They
            // bypass the window's normal dispatchKeyShortcutEvent pass.
            if (handlesTextActions() && event.isCtrlPressed() && !event.isAltPressed() && !event.isMetaPressed()) {
                if (code == KeyEvent.KEYCODE_Z)
                    return onTextContextMenuItem(event.isShiftPressed() ? android.R.id.redo : android.R.id.undo);
                if (!event.isShiftPressed()) {
                    switch (code) {
                        case KeyEvent.KEYCODE_A: return onTextContextMenuItem(android.R.id.selectAll);
                        case KeyEvent.KEYCODE_C: return onTextContextMenuItem(android.R.id.copy);
                        case KeyEvent.KEYCODE_X: return onTextContextMenuItem(android.R.id.cut);
                        case KeyEvent.KEYCODE_V: return onTextContextMenuItem(android.R.id.paste);
                        case KeyEvent.KEYCODE_Y: return onTextContextMenuItem(android.R.id.redo);
                    }
                }
            }
            if (!KeyEvent.isModifierKey(code))
                beginEditorInputAction();
            if (codeInput && (code == KeyEvent.KEYCODE_ENTER || code == KeyEvent.KEYCODE_NUMPAD_ENTER)
                && event.hasNoModifiers() && insertNewline())
                return true;
            return super.onKeyDown(code, event);
        }

        @Override
        public boolean onTextContextMenuItem(int id) {
            if (handlesTextActions() && ((TextActionHandler)getContext()).textAction(id)) return true;
            beginEditorInputAction();
            return super.onTextContextMenuItem(id);
        }

        private boolean handlesTextActions() {
            return this == field && hasFocus() && plainMultiline && !sensitive && getContext() instanceof TextActionHandler;
        }

        @Override
        public InputConnection onCreateInputConnection(EditorInfo info) {
            restoreEditorSelection();
            InputConnection connection = super.onCreateInputConnection(info);
            if (relay && connection != null) return relayConnection(connection);
            if (connection == null)
                return connection;
            if (getContext() instanceof DeleteSelectionHandler)
                connection = new SelectionConnection(connection);
            if (!managesSelection())
                return connection;
            // A platform restart can replace the connection without a host tap.
            ++selectionRevision;
            if (Build.VERSION.SDK_INT >= 34)
                return new EditorConnection34(connection);
            return Build.VERSION.SDK_INT >= 33 ? new EditorConnection33(connection) : new EditorConnection(connection);
        }

        private boolean deleteSelection() {
            Context owner = getContext();
            return this == field && hasFocus() && owner instanceof DeleteSelectionHandler &&
                ((DeleteSelectionHandler)owner).deleteSelection();
        }

        private final class SelectionConnection extends InputConnectionWrapper {
            SelectionConnection(InputConnection connection) { super(connection, false); }

            @Override public boolean deleteSurroundingText(int before, int after) {
                return ((before > 0 && after == 0 || before == 0 && after > 0) && deleteSelection()) || super.deleteSurroundingText(before, after);
            }

            @Override public boolean deleteSurroundingTextInCodePoints(int before, int after) {
                return ((before > 0 && after == 0 || before == 0 && after > 0) && deleteSelection()) || super.deleteSurroundingTextInCodePoints(before, after);
            }

            @Override public boolean sendKeyEvent(KeyEvent event) {
                int code = event.getKeyCode();
                return ((code == KeyEvent.KEYCODE_DEL || code == KeyEvent.KEYCODE_FORWARD_DEL) &&
                    event.getAction() == KeyEvent.ACTION_DOWN && event.hasNoModifiers() && deleteSelection()) ||
                    super.sendKeyEvent(event);
            }
        }

        private class EditorConnection extends InputConnectionWrapper {
            private final int revision = selectionRevision;

            EditorConnection(InputConnection connection) {
                super(connection, false);
            }

            boolean commitNewline(CharSequence text, int cursor) {
                return codeInput && cursor == 1 && text != null && "\n".contentEquals(text) && insertNewline();
            }

            // A keyboard can queue a selection/composition range calculated
            // before the editor's tap. Such ranges belong to that connection.
            boolean currentSelection() {
                return Field.this == field && managesSelection() && hasFocus() && revision == selectionRevision;
            }

            boolean currentRange(int start, int end) {
                return currentSelection() && (!editorSelectionPinned() || (start == editorStart && end == editorEnd));
            }

            boolean ignoreEmptyStartupEdit(CharSequence text) {
                return editorSelectionPinned() && (text == null || text.length() == 0);
            }

            @Override
            public boolean setSelection(int start, int end) {
                return currentRange(start, end) && super.setSelection(start, end);
            }

            @Override
            public boolean setComposingRegion(int start, int end) {
                return currentRange(start, end) && super.setComposingRegion(start, end);
            }

            @Override
            public boolean commitText(CharSequence text, int cursor) {
                if (!currentSelection())
                    return false;
                if (ignoreEmptyStartupEdit(text))
                    return true;
                beginEditorInputAction();
                return commitNewline(text, cursor) || super.commitText(text, cursor);
            }

            @Override
            public boolean setComposingText(CharSequence text, int cursor) {
                if (!currentSelection())
                    return false;
                if (ignoreEmptyStartupEdit(text))
                    return true;
                beginEditorInputAction();
                return super.setComposingText(text, cursor);
            }

            @Override
            public boolean sendKeyEvent(KeyEvent event) {
                return currentSelection() && super.sendKeyEvent(event);
            }

            @Override
            public boolean finishComposingText() {
                return currentSelection() && super.finishComposingText();
            }

            @Override
            public boolean performContextMenuAction(int action) {
                return currentSelection() && super.performContextMenuAction(action);
            }

            @Override
            public boolean deleteSurroundingText(int before, int after) {
                if (!currentSelection())
                    return false;
                if (before > 0 || after > 0)
                    beginEditorInputAction();
                return super.deleteSurroundingText(before, after);
            }

            @Override
            public boolean deleteSurroundingTextInCodePoints(int before, int after) {
                if (!currentSelection())
                    return false;
                if (before > 0 || after > 0)
                    beginEditorInputAction();
                return super.deleteSurroundingTextInCodePoints(before, after);
            }
        }

        @android.annotation.TargetApi(33)
        private class EditorConnection33 extends EditorConnection {
            EditorConnection33(InputConnection connection) {
                super(connection);
            }

            @Override
            public boolean commitText(CharSequence text, int cursor, TextAttribute attribute) {
                if (!currentSelection())
                    return false;
                if (ignoreEmptyStartupEdit(text))
                    return true;
                beginEditorInputAction();
                return commitNewline(text, cursor) || super.commitText(text, cursor, attribute);
            }

            @Override
            public boolean setComposingText(CharSequence text, int cursor, TextAttribute attribute) {
                if (!currentSelection())
                    return false;
                if (ignoreEmptyStartupEdit(text))
                    return true;
                beginEditorInputAction();
                return super.setComposingText(text, cursor, attribute);
            }

            @Override
            public boolean setComposingRegion(int start, int end, TextAttribute attribute) {
                return currentRange(start, end) && super.setComposingRegion(start, end, attribute);
            }
        }

        @android.annotation.TargetApi(34)
        private final class EditorConnection34 extends EditorConnection33 {
            EditorConnection34(InputConnection connection) {
                super(connection);
            }

            @Override
            public boolean replaceText(int start, int end, CharSequence text, int cursor, TextAttribute attribute) {
                if (!currentRange(start, end))
                    return false;
                beginEditorInputAction();
                return super.replaceText(start, end, text, cursor, attribute);
            }
        }

        void postSnapshot() {
            if (this != field || batchDepth != 0 || snapshotPosted)
                return;
            snapshotPosted = true;
            post(() -> {
                snapshotPosted = false;
                if (publishSnapshot())
                    changed();
            });
        }

        // The IME can move the selection before replacing text (including
        // Enter with auto-indent). Publish the resulting text and selection together.
        boolean publishSnapshot() {
            if (this != field || batchDepth != 0)
                return false;
            restoreEditorSelection();
            Editable text = getText();
            int start = getSelectionStart(), end = getSelectionEnd();
            if (text == null || start < 0 || end < 0)
                return false;
            String next = text.toString();
            int nextAnchor = next.codePointCount(0, Math.min(start, next.length()));
            int nextCaret = next.codePointCount(0, Math.min(end, next.length()));
            synchronized (TextBox.class) {
                if (pendingHostEdits != 0 || (next.equals(value) && nextAnchor == anchor && nextCaret == caret))
                    return false;
                value = next;
                anchor = nextAnchor;
                caret = nextCaret;
                return true;
            }
        }

        @Override
        public void onBeginBatchEdit() {
            super.onBeginBatchEdit();
            ++batchDepth;
        }

        @Override
        public void onEndBatchEdit() {
            super.onEndBatchEdit();
            if (batchDepth > 0) --batchDepth;
            postSnapshot();
        }

        private InputConnection relayConnection(InputConnection ordinary) {
            int epoch = connectionEpoch;
            return new InputConnectionWrapper(ordinary, false) {
                private boolean current() {
                    return relay && epoch == relayEpoch;
                }
                @Override public boolean setComposingText(CharSequence text, int position) {
                    if (!current()) return false;
                    boolean result = super.setComposingText(text, position);
                    if (result)
                        updateComposition();
                    return result;
                }
                @Override public boolean setComposingText(CharSequence text, int position, TextAttribute attributes) {
                    return setComposingText(text, position);
                }
                @Override public boolean commitText(CharSequence text, int position) {
                    if (!current()) return false;
                    forwardReplacement(epoch, composing, text);
                    composing = "";
                    return super.commitText("", 1);
                }
                @Override public boolean commitText(CharSequence text, int position, TextAttribute attributes) {
                    return commitText(text, position);
                }
                @Override public boolean finishComposingText() {
                    if (!current()) return false;
                    if (!composing.isEmpty()) {
                        composing = "";
                        super.commitText("", 1);
                    }
                    return super.finishComposingText();
                }
                private boolean delete(int before, int after, boolean points) {
                    if (!current()) return false;
                    if (!composing.isEmpty()) {
                        boolean result = points ? super.deleteSurroundingTextInCodePoints(before, after) : super.deleteSurroundingText(before, after);
                        if (result)
                            updateComposition();
                        return result;
                    }
                    for (int i = 0; i < Math.min(before, 256); ++i) forwardKey(epoch, 8);
                    for (int i = 0; i < Math.min(after, 256); ++i) forwardKey(epoch, 127);
                    return true;
                }
                @Override public boolean deleteSurroundingText(int before, int after) {
                    return delete(before, after, false);
                }
                @Override public boolean deleteSurroundingTextInCodePoints(int before, int after) {
                    return delete(before, after, true);
                }
            };
        }

        private void updateComposition() {
            String next = getText() == null ? "" : getText().toString();
            forwardReplacement(connectionEpoch, composing, next);
            composing = next;
        }

        @Override public boolean dispatchKeyEvent(KeyEvent event) {
            if (!relay) return super.dispatchKeyEvent(event);
            if (!composing.isEmpty()) {
                boolean consumed = super.dispatchKeyEvent(event);
                if (consumed) updateComposition();
                return consumed;
            }
            if (event.getAction() != KeyEvent.ACTION_DOWN) return true;
            int code;
            switch (event.getKeyCode()) {
                case KeyEvent.KEYCODE_DEL: code = 8; break;
                case KeyEvent.KEYCODE_FORWARD_DEL: code = 127; break;
                case KeyEvent.KEYCODE_TAB: code = 9; break;
                case KeyEvent.KEYCODE_ENTER: code = 10; break;
                case KeyEvent.KEYCODE_ESCAPE: code = 27; break;
                case KeyEvent.KEYCODE_DPAD_LEFT: code = 1; break;
                case KeyEvent.KEYCODE_DPAD_RIGHT: code = 2; break;
                case KeyEvent.KEYCODE_DPAD_UP: code = 3; break;
                case KeyEvent.KEYCODE_DPAD_DOWN: code = 4; break;
                case KeyEvent.KEYCODE_MOVE_HOME: code = 5; break;
                case KeyEvent.KEYCODE_MOVE_END: code = 6; break;
                default: code = event.getUnicodeChar(); break;
            }
            if (code > 0 && code <= Character.MAX_CODE_POINT) forwardKey(connectionEpoch, code);
            return true;
        }

        // Back with the keyboard up puts it away: typing is over.
        @Override
        public boolean onKeyPreIme(int keyCode, KeyEvent e) {
            if (this != field)
                return super.onKeyPreIme(keyCode, e);
            if (keyCode == KeyEvent.KEYCODE_BACK && e.getAction() == KeyEvent.ACTION_UP) {
                synchronized (TextBox.class) {
                    closed = true;
                }
                changed();
            }
            return super.onKeyPreIme(keyCode, e);
        }

        // (Android's selection end is the end that moves: the caret.)
        @Override
        protected void onSelectionChanged(int start, int end) {
            super.onSelectionChanged(start, end);
            postSnapshot();
        }
    }

    private static synchronized void forwardKey(int epoch, int code) {
        if (!relay || relayEpoch != epoch) return;
        if (forwarded.length() + Character.charCount(code) <= 1024) forwarded.appendCodePoint(code);
        changed();
    }

    private static synchronized void forwardReplacement(int epoch, String previous, CharSequence text) {
        if (!relay || relayEpoch != epoch) return;
        int common = 0;
        while (common < previous.length() && common < text.length()) {
            int ch = previous.codePointAt(common);
            if (ch != Character.codePointAt(text, common)) break;
            common += Character.charCount(ch);
        }
        int deleted = previous.codePointCount(common, previous.length());
        if (forwarded.length() + deleted > 1024) return;
        for (int i = 0; i < deleted; ++i) forwarded.append('\b');
        for (int i = common; i < text.length();) {
            int code = Character.codePointAt(text, i);
            if (forwarded.length() + Character.charCount(code) > 1024) break;
            if ((code >= 32 && code != 127) || code == '\n' || code == '\t') forwarded.appendCodePoint(code);
            i += Character.charCount(code);
        }
        changed();
    }

    private static void make(Activity a) {
        Field widget = new Field(a);
        field = widget;
        field.setAlpha(0f);
        field.setOnEditorActionListener((v, action, event) -> {
            if ((v.getInputType() & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0)
                return false;
            // A hardware Enter reaches TextView on both down and up. The
            // target can already be the next field by the time up arrives.
            // IME actions such as Done have no KeyEvent.
            if (event != null && (event.getAction() != KeyEvent.ACTION_DOWN || event.getRepeatCount() != 0))
                return true;
            synchronized (TextBox.class) {
                if (relay && field.connectionEpoch != relayEpoch) return false;
                enter++;
            }
            changed();
            return true;
        });
        field.addTextChangedListener(new TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence s, int start, int count, int after) {
            }
            @Override
            public void onTextChanged(CharSequence s, int start, int before, int count) {
            }
            @Override
            public void afterTextChanged(Editable s) {
                widget.postSnapshot();
            }
        });
        // The whole window (invisible): Android's Copy / Paste menu shows only
        // within its view. Touches never reach it — a NativeActivity takes
        // all input for the game (takeInputQueue).
        a.addContentView(field, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        // The keyboard's height, each time the window's insets or layout change
        // (the window isn't resized for it: adjustNothing, AndroidManifest.xml).
        field.setOnApplyWindowInsetsListener((v, insets) -> {
            measure(v, insets);
            return v.onApplyWindowInsets(insets);
        });
        if (Build.VERSION.SDK_INT >= 30)
            widget.setWindowInsetsAnimationCallback(new KeyboardMotion(widget));
        else
            widget.getViewTreeObserver().addOnGlobalLayoutListener(() -> measure(widget));
    }

    @android.annotation.TargetApi(30)
    private static final class KeyboardMotion extends android.view.WindowInsetsAnimation.Callback {
        private final Field widget;
        private android.view.WindowInsetsAnimation motion;
        private boolean opening;
        private int measuredCover;

        KeyboardMotion(Field widget) {
            super(DISPATCH_MODE_CONTINUE_ON_SUBTREE);
            this.widget = widget;
        }

        @Override public void onPrepare(android.view.WindowInsetsAnimation animation) {
            if ((animation.getTypeMask() & WindowInsets.Type.ime()) != 0) {
                motion = animation;
                synchronized (TextBox.class) { opening = keyboard == 0; }
                measuredCover = -1;
                widget.movingKeyboard = true;
                widget.keyboardTarget = null;
            }
        }

        // After rotation Android 11 can animate to an obsolete IME frame
        // covering almost all of a portrait window. Its corrected layout
        // arrives just after onEnd. Only defer this case, never cap the IME.
        private boolean provisional(WindowInsets target) {
            if (!opening || target == null) return false;
            View root = widget.getRootView();
            int height = root.getHeight();
            return height > root.getWidth() && target.getInsets(WindowInsets.Type.ime()).bottom > height - height / 5;
        }

        // On the first moving frame WindowManager can already have the
        // correct inset although root insets still reflect the old target.
        // Read once per affected animation, never on the normal typing path.
        private int currentCover(int end) {
            try {
                Activity owner = (Activity)widget.getContext();
                android.view.WindowMetrics metrics = owner.getWindowManager().getCurrentWindowMetrics();
                int ime = metrics.getWindowInsets().getInsets(WindowInsets.Type.ime()).bottom;
                if (ime <= 0 || ime >= end) return 0;
                View root = widget.getRootView();
                int[] origin = new int[2];
                root.getLocationOnScreen(origin);
                int cover = origin[1] + root.getHeight() - (metrics.getBounds().bottom - ime);
                return cover > 0 && cover < end ? cover : 0;
            } catch (RuntimeException unavailable) {
                // A window can be detached during a configuration change.
                return 0;
            }
        }

        @Override public WindowInsets onProgress(WindowInsets insets,
                java.util.List<android.view.WindowInsetsAnimation> running) {
            if (motion != null && running.contains(motion)) {
                int ime = WindowInsets.Type.ime();
                int h = insets.getInsets(ime).bottom;
                if (h > 0 && provisional(widget.keyboardTarget)) {
                    int end = widget.keyboardTarget.getInsets(ime).bottom;
                    if (measuredCover < 0) measuredCover = currentCover(end);
                    h = Math.round(Math.min(1f, (float)h / end) * measuredCover);
                }
                keyboardHeight(widget, h, insets.isVisible(ime), false);
            }
            return insets;
        }

        @Override public void onEnd(android.view.WindowInsetsAnimation animation) {
            if (motion == animation) {
                motion = null;
                widget.movingKeyboard = false;
                WindowInsets target = widget.keyboardTarget != null ? widget.keyboardTarget : widget.getRootWindowInsets();
                if (provisional(target)) {
                    // A fresh layout or a new animation supersedes this
                    // callback. A genuinely tall keyboard still takes effect.
                    widget.keyboardTarget = target;
                    widget.postOnAnimation(() -> {
                        if (!widget.movingKeyboard && widget.keyboardTarget == target)
                            measure(widget, target);
                    });
                } else {
                    measure(widget, target);
                }
            }
        }
    }

    private static void measure(Field v) {
        if (v != null) measure(v, v.getRootWindowInsets());
    }

    private static void measure(View v, WindowInsets w) {
        if (v != field || !v.isAttachedToWindow() || w == null)
            return;
        if (field.movingKeyboard) {
            field.keyboardTarget = w;
            return;
        }
        field.keyboardTarget = null;
        int h;
        boolean visible;
        if (Build.VERSION.SDK_INT >= 30) {
            h = w.getInsets(WindowInsets.Type.ime()).bottom;
            visible = w.isVisible(WindowInsets.Type.ime());
        } else {
            Rect r = new Rect();
            v.getWindowVisibleDisplayFrame(r);
            View root = v.getRootView();
            int[] origin = new int[2];
            root.getLocationOnScreen(origin);
            int overlap = origin[1] + root.getHeight() - r.bottom;
            WindowInsets window = root.getRootWindowInsets();
            h = Device.legacyKeyboardBottom(overlap, w.getStableInsetBottom(),
                window == null ? 0 : window.getStableInsetBottom());
            visible = h > 0;
        }
        keyboardHeight(field, h, visible, true);
    }

    private static void keyboardHeight(Field v, int h, boolean visible, boolean settled) {
        if (v != field || !v.isAttachedToWindow()) return;
        // During an overlay handoff these insets still belong to the old window.
        if (v.awaitingKeyboardOwner) {
            h = 0;
            visible = false;
        }
        // A floating IME can be visible with zero bottom inset. Keep the
        // animated inset separate so it only affects the window geometry.
        boolean shown = visible || h > 0;
        boolean dismissed = false;
        synchronized (TextBox.class) {
            if (shown && v.hasFocus() && v.getShowSoftInputOnFocus()) {
                v.sawKeyboard = true;
                keyboardRequestedUntil = 0;
            } else if (!shown && settled && v.sawKeyboard) {
                v.sawKeyboard = false;
                dismissed = v.hasFocus() && v.hasWindowFocus() && v.getShowSoftInputOnFocus();
                if (dismissed) closed = true;
            }
            if (keyboard != h || keyboardVisible != shown || dismissed) {
                keyboard = h;
                keyboardVisible = shown;
                changed();
            }
        }
        if (dismissed) {
            Activity activity = (Activity)v.getContext();
            Device.endTextInput(activity, activity.getWindow());
        }
    }

    // From the game's thread: the keyboard's height (window pixels), 0: down.
    public static synchronized int keyboard() {
        return keyboard;
    }

    public static synchronized boolean keyboardActive() {
        return keyboardVisible || SystemClock.uptimeMillis() < keyboardRequestedUntil;
    }

    private static int units(String s, int chars) {
        int n = s.codePointCount(0, s.length());
        return s.offsetByCodePoints(0, Math.max(0, Math.min(chars, n)));
    }

    private static int utf8Bytes(CharSequence text, int start, int end) {
        int length = 0;
        for (int i = start; i < end; i++) {
            char c = text.charAt(i);
            if (Character.isHighSurrogate(c) && i + 1 < end && Character.isLowSurrogate(text.charAt(i + 1))) {
                length += 4;
                i++;
            } else {
                length += c < 0x80 ? 1 : c < 0x800 ? 2 : 3;
            }
        }
        return length;
    }

    private static InputFilter byteLimit(int limit) {
        return (source, start, end, current, left, right) -> {
            if (start == end)
                return null;
            int units = current.length() - (right - left) + (end - start);
            if (units > limit)
                return current.subSequence(left, right);
            for (int i = start; i < end; i++) {
                if (source.charAt(i) == 0)
                    return current.subSequence(left, right);
            }
            if (units <= limit / 3)
                return null;
            int bytes = utf8Bytes(current, 0, left) + utf8Bytes(source, start, end) +
                utf8Bytes(current, right, current.length());
            return bytes <= limit ? null : current.subSequence(left, right);
        };
    }

    public interface PromptResult {
        void finish(AlertDialog dialog, byte[] value);
    }

    // Keep the prompt type independent of the Activity so the SDK tests
    // can check the flags without opening an Android window.
    static final class PromptInput {
        final boolean multiline, secret, address;
        final int type, options;

        PromptInput(int flags) {
            multiline = (flags & 4) != 0;
            secret = (flags & 8) != 0;
            boolean numeric = (flags & 2) != 0 && !secret;
            address = (flags & 16) != 0 && !numeric && !multiline && !secret;
            if (numeric) {
                type = InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_SIGNED | InputType.TYPE_NUMBER_FLAG_DECIMAL;
            } else if (address) {
                type = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
            } else {
                type = InputType.TYPE_CLASS_TEXT | (multiline ? InputType.TYPE_TEXT_FLAG_MULTI_LINE : 0)
                    | (secret ? InputType.TYPE_TEXT_VARIATION_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS : 0);
            }
            options = (multiline ? EditorInfo.IME_ACTION_NONE : EditorInfo.IME_ACTION_DONE)
                | EditorInfo.IME_FLAG_NO_EXTRACT_UI
                | (address ? EditorInfo.IME_FLAG_NO_FULLSCREEN : 0)
                | (secret || address ? EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING : 0);
        }
    }

    // The platform command uses UTF-8 bytes, including for its size limit.
    // Keep the original value intact when it already exceeds the new limit.
    public static AlertDialog prompt(Activity activity, byte[] initial, byte[] caption, int flags,
                                     int limit, PromptResult result) {
        PromptInput input = new PromptInput(flags);
        int theme = (flags & 1) != 0 ? android.R.style.Theme_Material_Dialog_Alert : 0;
        AlertDialog.Builder builder = new AlertDialog.Builder(activity, theme);
        EditText valueField = new EditText(builder.getContext());
        valueField.setSingleLine(!input.multiline);
        valueField.setInputType(input.type);
        valueField.setImeOptions(input.options);
        setFieldPrivacy(valueField, input.secret || input.address);
        valueField.setText(new String(initial, StandardCharsets.UTF_8));
        valueField.setSelectAllOnFocus(true);
        valueField.setFilters(new InputFilter[]{byteLimit(limit)});
        if (caption.length > 0) builder.setTitle(new String(caption, StandardCharsets.UTF_8));
        AlertDialog dialog = builder.setView(valueField)
            .setPositiveButton(android.R.string.ok, null)
            .setNegativeButton(android.R.string.cancel, (d, which) -> d.cancel()).create();
        if (input.secret) dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE |
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        dialog.setOnCancelListener(d -> result.finish(dialog, null));
        dialog.setOnShowListener(d -> {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
                String current = valueField.getText().toString();
                byte[] bytes = current.getBytes(StandardCharsets.UTF_8);
                if (bytes.length > limit || current.indexOf(0) != -1
                        || !current.equals(new String(bytes, StandardCharsets.UTF_8))) {
                    valueField.selectAll();
                    return;
                }
                result.finish(dialog, bytes);
                dialog.dismiss();
            });
            valueField.setOnEditorActionListener((v, action, event) -> {
                if (input.multiline || action != EditorInfo.IME_ACTION_DONE) return false;
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
                return true;
            });
            valueField.requestFocus();
        });
        return dialog;
    }

    private static boolean horizontalSpace(char value) {
        return value == ' ' || value == '\t';
    }

    private static InputFilter lineIndent(int limit) {
        InputFilter withinLimit = byteLimit(limit);
        return (source, start, end, current, left, right) -> {
            // The IME inserts Enter as one LF. Leave composed text and
            // multi-character commits, including multiline paste, intact.
            if (end - start != 1 || source.charAt(start) != '\n')
                return null;
            int begin = left;
            while (begin > 0 && current.charAt(begin - 1) != '\n')
                --begin;
            int prefix = begin;
            while (prefix < left && horizontalSpace(current.charAt(prefix)))
                ++prefix;
            int before = left;
            while (before > prefix && horizontalSpace(current.charAt(before - 1)))
                --before;
            int after = right;
            while (after < current.length() && horizontalSpace(current.charAt(after)))
                ++after;
            char following = after < current.length() ? current.charAt(after) : 0;
            char preceding = before > prefix ? current.charAt(before - 1) : 0;
            boolean opensBlock = (preceding == '{' && following != '}') ||
                (preceding == '[' && following != ']') || (preceding == '(' && following != ')');
            String extra = opensBlock ? (prefix > begin && current.charAt(prefix - 1) == '\t' ? "\t" : "    ") : "";
            if (prefix == begin && extra.isEmpty())
                return null;
            String replacement = "\n" + current.subSequence(begin, prefix) + extra;
            return withinLimit.filter(replacement, 0, replacement.length(), current, left, right) == null
                ? replacement : null;
        };
    }

    private static void hostEdit(Activity a, Runnable edit) {
        synchronized (TextBox.class) {
            ++pendingHostEdits;
        }
        a.runOnUiThread(() -> {
            try {
                edit.run();
            } finally {
                boolean updated;
                synchronized (TextBox.class) {
                    --pendingHostEdits;
                    updated = field != null && field.getContext() == a && field.publishSnapshot();
                }
                if (updated)
                    changed();
            }
        });
    }

    public static void show(final Activity a, final String text, final int at, final int limit, final boolean readonly,
                            final boolean multiline, final boolean secret, final boolean autoIndent) {
        show(a, text, at, at, limit, readonly, multiline, secret, autoIndent);
    }

    public static void show(final Activity a, final String text, final int at, final int from, final int limit,
                            final boolean readonly, final boolean multiline, final boolean secret, final boolean autoIndent) {
        show(a, text, at, from, limit, readonly, multiline, secret, autoIndent, false);
    }

    public static void showRelay(final Activity a, final boolean multiline, final boolean secret) {
        show(a, "", 0, 0, 4096, false, multiline, secret, false, true);
    }

    private static void setFieldPrivacy(View view, boolean secret) {
        view.setSaveEnabled(!secret);
        if (Build.VERSION.SDK_INT >= 26)
            view.setImportantForAutofill(secret ? View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS :
                View.IMPORTANT_FOR_AUTOFILL_AUTO);
        // Content Capture was introduced in Q, but View's setter is API 30.
        if (Build.VERSION.SDK_INT >= 30)
            view.setImportantForContentCapture(secret ? View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS :
                View.IMPORTANT_FOR_CONTENT_CAPTURE_AUTO);
    }

    private static void show(final Activity a, final String text, final int at, final int from, final int limit,
                             final boolean readonly, final boolean multiline, final boolean secret,
                             final boolean autoIndent, final boolean relayMode) {
        final int epoch;
        synchronized (TextBox.class) {
            epoch = ++relayEpoch;
            relay = relayMode;
            forwarded.setLength(0);
            keyboardRequestedUntil = readonly ? 0 : SystemClock.uptimeMillis() + KEYBOARD_REQUEST_TIMEOUT_MS;
        }
        hostEdit(a, () -> {
            if (epoch != relayEpoch) return;
            if (field != null && field.getContext() != a)
                release((Activity)field.getContext());
            synchronized (TextBox.class) {
                value = sent = text;
                caret = sentCaret = at;
                anchor = sentAnchor = from;
                enter = 0;
                closed = false;
            }
            // Switching between two ordinary multi-line editors does not
            // require a new soft keyboard or another system-bar transition.
            // Keep the IME window, but discard composition from the old field.
            boolean plain = multiline && !secret && !readonly && !autoIndent && !relayMode;
            if (plain && field != null && field.plainMultiline && field.hasFocus() &&
                field.hasWindowFocus() && field.sawKeyboard && !field.awaitingKeyboardOwner && !field.movingKeyboard && field.batchDepth == 0) {
                field.connectionEpoch = epoch;
                field.composing = "";
                ++field.selectionRevision;
                field.setFilters(new InputFilter[] {byteLimit(limit)});
                Editable editable = field.getText();
                BaseInputConnection.removeComposingSpans(editable);
                editable.replace(0, editable.length(), text);
                field.placeEditorSelection(units(text, from), units(text, at));
                InputMethodManager imm = (InputMethodManager)a.getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null) {
                    if (!field.managesSelection() && Build.VERSION.SDK_INT >= 33) imm.invalidateInput(field);
                    else imm.restartInput(field);
                }
                return;
            }
            if (readonly) {
                KeyboardDiagnostics.end(a, a.getWindow());
                Device.endTextInput(a, a.getWindow());
            } else {
                KeyboardDiagnostics.begin(a, a.getWindow());
            }
            if (field == null)
                make(a);
            // Never let text from a password field briefly become ordinary
            // text when the same invisible widget is reused for another field.
            boolean switchPrivacy = field.sensitive != secret;
            if (field.sensitive) field.setText("");
            field.sensitive = secret;
            setFieldPrivacy(field, secret);
            field.plainMultiline = plain;
            field.connectionEpoch = epoch;
            field.composing = "";
            callbacksEnabled = true;
            // Line breaks and IME privacy are independent. An encrypted note
            // still needs Enter, unlike a single-line password prompt.
            boolean lines = multiline;
            field.editorStart = field.editorEnd = -1;
            field.codeInput = lines && !readonly && !secret && autoIndent;
            ++field.selectionRevision;
            field.setTextIsSelectable(readonly);
            field.setSingleLine(!lines);
            int type = InputType.TYPE_CLASS_TEXT;
            int ime = EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN;
            if (secret) {
                type |= InputType.TYPE_TEXT_VARIATION_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
                ime |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
            }
            if (lines) {
                type |= InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
            }
            field.setInputType(type);
            field.setHorizontallyScrolling(field.codeInput || !lines);
            field.setImeOptions(ime | (lines ? EditorInfo.IME_ACTION_NONE : EditorInfo.IME_ACTION_DONE));
            if (readonly)
                field.setKeyListener(null);
            field.setFilters(field.codeInput
                ? new InputFilter[] {lineIndent(limit), byteLimit(limit)}
                : new InputFilter[] {byteLimit(limit)});
            field.setFocusableInTouchMode(true);
            field.setShowSoftInputOnFocus(!readonly);
            field.setText(text);
            int start = units(text, from), end = units(text, at);
            field.placeEditorSelection(start, end);
            boolean keyboardFocusChanged = !readonly && Device.deferKeyboardUntilTextInput(a.getWindow(), false);
            field.awaitingKeyboardOwner = !readonly && (keyboardFocusChanged || field.awaitingKeyboardOwner);
            field.keyboardOwnerAfter = SystemClock.uptimeMillis() + 140;
            if (field.awaitingKeyboardOwner) {
                field.sawKeyboard = false;
                synchronized (TextBox.class) {
                    keyboard = 0;
                    keyboardVisible = false;
                }
            }
            if (!readonly) {
                // A queued host edit can run after the initial request's deadline.
                synchronized (TextBox.class) {
                    if (epoch == relayEpoch)
                        keyboardRequestedUntil = SystemClock.uptimeMillis() + KEYBOARD_REQUEST_TIMEOUT_MS;
                }
            }
            if (!readonly) {
                WindowInsetsController bars = Build.VERSION.SDK_INT >= 30 ? a.getWindow().getInsetsController() : null;
                boolean light = bars != null &&
                    (bars.getSystemBarsAppearance() & WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS) != 0;
                Device.beginTextInput(a, a.getWindow(), light);
            }
            field.requestFocus();
            field.placeEditorSelection(start, end);
            InputMethodManager imm = (InputMethodManager)a.getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null) {
                if (readonly)
                    imm.hideSoftInputFromWindow(field.getWindowToken(), 0);
                else {
                    if (field.managesSelection() || relayMode || switchPrivacy)
                        imm.restartInput(field);
                    if (keyboardFocusChanged) {
                        Field target = field;
                        // Wait for the window flags to reach WindowManager before asking the IME.
                        target.postOnAnimation(() -> requestKeyboard(imm, target, epoch, 0));
                    } else {
                        requestKeyboard(imm, field, epoch, 0);
                    }
                }
            }
            if (Build.VERSION.SDK_INT < 30)
                field.post(() -> measure(field));
        });
    }

    private static void requestKeyboard(InputMethodManager imm, Field target, int epoch, int attempt) {
        if (field != target || target.connectionEpoch != epoch || epoch != relayEpoch ||
            !target.isAttachedToWindow() || !target.getShowSoftInputOnFocus()) return;
        Activity activity = (Activity)target.getContext();
        if (activity.isFinishing() || activity.isDestroyed()) return;

        if (target.hasWindowFocus()) {
            if (!target.hasFocus()) target.requestFocus();
            if (target.hasFocus() && !target.sawKeyboard) {
                boolean served = imm.isActive(target);
                if (target.awaitingKeyboardOwner && !served && (attempt == 0 || attempt == 4)) {
                    imm.restartInput(target);
                }
                imm.showSoftInput(target, InputMethodManager.SHOW_IMPLICIT);
                // A keyboard already on screen can reject a new show request
                // while successfully switching its served view.
                if (target.awaitingKeyboardOwner && SystemClock.uptimeMillis() >= target.keyboardOwnerAfter &&
                    (served || imm.isActive(target))) {
                    target.awaitingKeyboardOwner = false;
                }
                if (!target.awaitingKeyboardOwner) measure(target);
            }
        }
        if ((target.awaitingKeyboardOwner || !target.sawKeyboard) && attempt < 24) {
            target.postDelayed(() -> requestKeyboard(imm, target, epoch, attempt + 1), 48);
        } else {
            changed();
        }
    }

    /** Handle a Back callback that arrives at the activity with the IME up. */
    public static boolean dismissForBack(Activity a) {
        if (field == null || field.getContext() != a || !field.hasFocus() || !keyboardActive())
            return false;
        synchronized (TextBox.class) {
            closed = true;
        }
        hide(a, false);
        changed();
        return true;
    }

    public static void hide(final Activity a) {
        hide(a, true);
    }

    private static void hide(final Activity a, final boolean finishInput) {
        final int epoch;
        synchronized (TextBox.class) {
            epoch = ++relayEpoch;
            keyboardRequestedUntil = 0;
        }
        a.runOnUiThread(() -> {
            if (epoch != relayEpoch || field == null || field.getContext() != a)
                return;
            KeyboardDiagnostics.end(a, a.getWindow());
            field.sawKeyboard = false;
            field.awaitingKeyboardOwner = false;
            InputMethodManager imm = (InputMethodManager)a.getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null)
                imm.hideSoftInputFromWindow(field.getWindowToken(), 0);
            if (menu != null)
                menu.finish();
            field.clearFocus();
            if (finishInput && field.sensitive) {
                field.composing = "";
                field.setText("");
                synchronized (TextBox.class) {
                    sent = value = "";
                    caret = anchor = sentCaret = sentAnchor = enter = 0;
                    forwarded.setLength(0);
                }
            }
            Device.endTextInput(a, a.getWindow());
        });
    }

    // A NativeActivity may be recreated in the same process. Release its UI
    // objects after the game stops; delayed layout/IME callbacks are ignored.
    public static void release(final Activity a) {
        // The UI thread may currently be waiting for the native game thread to
        // stop. Suppress callbacks now, before posting view teardown to that UI.
        callbacksEnabled = false;
        a.runOnUiThread(() -> {
            if (field == null || field.getContext() != a)
                return;
            KeyboardDiagnostics.end(a, a.getWindow());
            Field previous = field;
            field = null;
            InputMethodManager imm = (InputMethodManager)a.getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null)
                imm.hideSoftInputFromWindow(previous.getWindowToken(), 0);
            if (menu != null) {
                menu.finish();
                menu = null;
            }
            previous.clearFocus();
            if (previous.getParent() instanceof ViewGroup)
                ((ViewGroup)previous.getParent()).removeView(previous);
            Device.endTextInput(a, a.getWindow());
            synchronized (TextBox.class) {
                value = sent = "";
                caret = anchor = sentCaret = sentAnchor = enter = keyboard = 0;
                keyboardVisible = false;
                keyboardRequestedUntil = 0;
                closed = false;
            }
        });
    }

    // The caret and the selection's other end where the game put them (a
    // tap, a drag across the text).
    public static void setCaret(final Activity a, final int at, final int from) {
        hostEdit(a, () -> {
            if (field == null || field.getContext() != a)
                return;
            Editable text = field.getText();
            String current = text.toString();
            int start = units(current, from), end = units(current, at);
            // The next IME commit would otherwise replace the composing span
            // at the old caret, even after a tap moved the selection.
            boolean composing = BaseInputConnection.getComposingSpanStart(text) >= 0;
            if (!composing && start == field.getSelectionStart() && end == field.getSelectionEnd())
                return;
            if (composing)
                BaseInputConnection.removeComposingSpans(text);
            field.placeEditorSelection(start, end);
            if (field.managesSelection()) {
                ++field.selectionRevision;
                field.refreshEditorConnection();
            } else if (composing && field.hasFocus()) {
                InputMethodManager imm = (InputMethodManager)a.getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null)
                    imm.restartInput(field);
            }
        });
    }

    // Android's own Copy / Paste menu (a floating one, as over any text), over
    // the game's selected text at x, y, w, h (window pixels); w 0: away. The
    // field is invisible, so it can't show one where the text is by itself;
    // what's picked is done to the field, and comes back through take().
    public static void menu(final Activity a, final int x, final int y, final int w, final int h) {
        a.runOnUiThread(() -> {
            if (menu != null)
                menu.finish();
            if (field == null || w <= 0)
                return;
            int[] at = new int[2];
            field.getLocationInWindow(at);
            menuAt.set(x - at[0], y - at[1], x - at[0] + w, y - at[1] + h);
            menu = field.startActionMode(new ActionMode.Callback2() {
                @Override
                public boolean onCreateActionMode(ActionMode m, Menu items) {
                    return true;
                }
                @Override
                public boolean onPrepareActionMode(ActionMode m, Menu items) {
                    items.clear();
                    if (field.hasSelection()) {
                        items.add(Menu.NONE, android.R.id.cut, 0, android.R.string.cut);
                        items.add(Menu.NONE, android.R.id.copy, 1, android.R.string.copy);
                    }
                    items.add(Menu.NONE, android.R.id.paste, 2, android.R.string.paste);
                    if (field.length() > 0)
                        items.add(Menu.NONE, android.R.id.selectAll, 3, android.R.string.selectAll);
                    return true;
                }
                @Override
                public boolean onActionItemClicked(ActionMode m, MenuItem item) {
                    int id = item.getItemId();
                    field.onTextContextMenuItem(id);
                    if (id == android.R.id.selectAll)
                        m.invalidate(); // now Copy / Cut
                    else
                        m.finish();
                    return true;
                }
                @Override
                public void onDestroyActionMode(ActionMode m) {
                    if (menu == m)
                        menu = null;
                }
                @Override
                public void onGetContentRect(ActionMode m, View v, Rect out) {
                    out.set(menuAt);
                }
            }, ActionMode.TYPE_FLOATING);
        });
    }

    // Android's own selection handle (0: the start's, 1: the end's), as the
    // phone's theme draws it (its accent colour): {width, height, pixels...}
    // (ARGB, unpremultiplied), or null. The game draws it under its own
    // selected text — Android's handles show only over its own field.
    public static int[] handle(final Activity a, final int which) {
        try {
            // The phone's default look (the game's window has the old one).
            Context themed = new ContextThemeWrapper(a, android.R.style.Theme_DeviceDefault);
            TypedArray t = themed.obtainStyledAttributes(new int[] {which == 0 ? android.R.attr.textSelectHandleLeft : android.R.attr.textSelectHandleRight});
            Drawable d = t.getDrawable(0);
            t.recycle();
            if (d == null)
                return null;
            int w = d.getIntrinsicWidth(), h = d.getIntrinsicHeight();
            if (w <= 0 || h <= 0 || w > 256 || h > 256)
                return null;
            Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            d.setBounds(0, 0, w, h);
            d.draw(new Canvas(b));
            int[] out = new int[2 + w * h];
            out[0] = w;
            out[1] = h;
            b.getPixels(out, 2, w, 0, 0, w, h);
            b.recycle();
            return out;
        } catch (Exception e) {
            return null;
        }
    }

    // A key the game's input queue got while typing (a hardware keyboard, or
    // a keyboard that sends Delete as a key): into the field, as if typed there.
    public static void key(final Activity a, final int action, final int code, final int meta) {
        a.runOnUiThread(() -> {
            if (field != null)
                field.dispatchKeyEvent(new KeyEvent(0, 0, action, code, 0, meta));
        });
    }

    // What changed since the last call: "at,deleted,caret,anchor,flags,inserted"
    // — at -1: nothing changed; caret -1: as it was (anchor: the selection's
    // other end); flags 1: Enter, 2: closed.
    public static synchronized String take() {
        if (pendingHostEdits != 0)
            return null;
        if (relay) {
            if (forwarded.length() == 0 && enter == 0 && !closed) return null;
            int flags = (enter > 0 ? 1 : 0) | (closed ? 2 : 0);
            String output = (forwarded.length() != 0 ? "0" : "-1") + ",0,-1,-1," + flags + "," + forwarded;
            forwarded.setLength(0);
            enter = 0;
            closed = false;
            return output;
        }
        boolean changed = !value.equals(sent);
        if (!changed && caret == sentCaret && anchor == sentAnchor && enter == 0 && !closed)
            return null;
        int head = 0;
        int from = 0, to = value.length(), oldTo = sent.length();
        if (changed) {
            while (from < to && from < oldTo) {
                int code = value.codePointAt(from);
                if (code != sent.codePointAt(from))
                    break;
                from += Character.charCount(code);
                head++;
            }
            while (to > from && oldTo > from) {
                int code = value.codePointBefore(to);
                if (code != sent.codePointBefore(oldTo))
                    break;
                int size = Character.charCount(code);
                to -= size;
                oldTo -= size;
            }
        }
        StringBuilder out = new StringBuilder();
        out.append(changed ? head : -1).append(',').append(changed ? sent.codePointCount(from, oldTo) : 0).append(',');
        boolean moved = changed || caret != sentCaret || anchor != sentAnchor;
        out.append(moved ? caret : -1).append(',').append(moved ? anchor : -1).append(',');
        out.append((enter > 0 ? 1 : 0) | (closed ? 2 : 0)).append(',');
        if (changed)
            out.append(value, from, to);
        sent = value;
        sentCaret = caret;
        sentAnchor = anchor;
        enter = 0;
        closed = false;
        return out.toString();
    }
}
