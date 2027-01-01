package engine;

import android.app.Activity;
import android.content.Context;
import android.graphics.Rect;
import android.os.Bundle;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewParent;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import android.widget.Button;
import android.widget.FrameLayout;
import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;

/** Virtual buttons supplied by the canvas application. This view paints nothing. */
public final class CanvasAccessibility extends View
        implements AccessibilityManager.AccessibilityStateChangeListener,
                   AccessibilityManager.TouchExplorationStateChangeListener {
    private static WeakReference<CanvasAccessibility> current = new WeakReference<>(null);
    private static long newestEpoch;
    private static final int NONE = 0;
    private static final int FIELDS = 8;
    private static native boolean nativeClick(long epoch, int context, int id);
    private static native void nativeClear(long epoch);

    private static final class Node {
        final int id, flags;
        final Rect bounds;
        final String label;

        Node(int id, int flags, Rect bounds, String label) {
            this.id = id;
            this.flags = flags;
            this.bounds = bounds;
            this.label = label;
        }

        boolean enabled() { return (flags & 1) != 0; }
        boolean selected() { return (flags & 2) != 0; }

        boolean same(Node other) {
            return other != null && flags == other.flags && bounds.equals(other.bounds) && label.equals(other.label);
        }
    }

    private final AccessibilityManager manager;
    private final long epoch;
    private final Provider provider = new Provider();
    private LinkedHashMap<Integer, Node> nodes = new LinkedHashMap<>();
    private int context, width, height, focused, hovered;

    private CanvasAccessibility(Activity owner, long epoch) {
        super(owner);
        this.epoch = epoch;
        manager = owner.getSystemService(AccessibilityManager.class);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
    }

    public static void publish(Activity owner, long epoch, int context, int width, int height,
            int[] records, byte[] labels) {
        owner.runOnUiThread(() -> {
            if (epoch < newestEpoch || owner.isDestroyed() || owner.isFinishing()) return;
            newestEpoch = epoch;
            CanvasAccessibility view = current.get();
            if (view != null && (view.getContext() != owner || view.epoch != epoch)) {
                view.removeFromWindow();
                view = null;
            }
            if (records.length == 0) {
                if (view != null) view.removeFromWindow();
                return;
            }
            if (view == null) {
                view = new CanvasAccessibility(owner, epoch);
                current = new WeakReference<>(view);
                owner.addContentView(view, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            }
            view.replace(context, width, height, records, labels);
        });
    }

    public static void release(Activity owner, long epoch) {
        owner.runOnUiThread(() -> {
            if (epoch == newestEpoch) newestEpoch++;
            CanvasAccessibility view = current.get();
            if (view != null && view.getContext() == owner && view.epoch == epoch) view.removeFromWindow();
        });
    }

    private void removeFromWindow() {
        resetInteraction();
        nodes.clear();
        ViewParent parent = getParent();
        if (parent instanceof ViewGroup) ((ViewGroup)parent).removeView(this);
        if (current.get() == this) current.clear();
    }

    private void replace(int context, int width, int height, int[] records, byte[] labels) {
        LinkedHashMap<Integer, Node> next = new LinkedHashMap<>();
        for (int i = 0; i + FIELDS <= records.length; i += FIELDS) {
            int id = records[i], offset = records[i + 6], size = records[i + 7];
            Rect bounds = new Rect(records[i + 1], records[i + 2], records[i + 3], records[i + 4]);
            if (id <= 0 || size <= 0 || offset < 0 || offset > labels.length - size ||
                    next.containsKey(id) || !bounds.intersect(0, 0, width, height)) continue;
            String label = new String(labels, offset, size, StandardCharsets.UTF_8);
            next.put(id, new Node(id, records[i + 5], bounds, label));
        }
        if (this.context == context && this.width == width && this.height == height && sameNodes(next)) return;

        if (this.context != context || !next.containsKey(focused)) changeFocus(NONE);
        if (this.context != context || !next.containsKey(hovered)) changeHover(NONE);
        this.context = context;
        this.width = width;
        this.height = height;
        nodes = next;
        treeChanged();
    }

    private boolean sameNodes(LinkedHashMap<Integer, Node> next) {
        if (next.size() != nodes.size()) return false;
        java.util.Iterator<Node> old = nodes.values().iterator();
        for (Node node : next.values()) {
            Node before = old.next();
            if (node.id != before.id || !node.same(before)) return false;
        }
        return true;
    }

    private boolean ready() {
        return isShown() && isAttachedToWindow() && hasWindowFocus() &&
            manager != null && manager.isEnabled() && width == getWidth() && height == getHeight();
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        if (manager != null) {
            manager.addAccessibilityStateChangeListener(this);
            manager.addTouchExplorationStateChangeListener(this);
        }
    }

    @Override protected void onDetachedFromWindow() {
        resetInteraction();
        if (manager != null) {
            manager.removeAccessibilityStateChangeListener(this);
            manager.removeTouchExplorationStateChangeListener(this);
        }
        super.onDetachedFromWindow();
    }

    @Override public void onWindowFocusChanged(boolean active) {
        super.onWindowFocusChanged(active);
        if (!active) resetInteraction();
        treeChanged();
    }

    @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
        super.onSizeChanged(w, h, oldW, oldH);
        if (w != width || h != height) resetInteraction();
        treeChanged();
    }

    @Override public void onAccessibilityStateChanged(boolean enabled) {
        if (!enabled) resetInteraction();
        else treeChanged();
    }

    @Override public void onTouchExplorationStateChanged(boolean enabled) {
        if (!enabled) resetInteraction();
    }

    private void resetInteraction() {
        changeFocus(NONE);
        changeHover(NONE);
        nativeClear(epoch);
    }

    private void sendNodeEvent(int id, int type) {
        Node node = nodes.get(id);
        ViewParent parent = getParent();
        if (node == null || parent == null || manager == null || !manager.isEnabled() || !isAttachedToWindow()) return;
        AccessibilityEvent event = AccessibilityEvent.obtain(type);
        event.setSource(this, id);
        event.setClassName(Button.class.getName());
        event.setPackageName(getContext().getPackageName());
        event.setEnabled(node.enabled());
        event.getText().add(node.label);
        parent.requestSendAccessibilityEvent(this, event);
    }

    private void treeChanged() {
        ViewParent parent = getParent();
        if (parent == null || manager == null || !manager.isEnabled() || !isAttachedToWindow()) return;
        AccessibilityEvent event = AccessibilityEvent.obtain(AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED);
        event.setContentChangeTypes(AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE);
        event.setSource(this);
        event.setPackageName(getContext().getPackageName());
        parent.requestSendAccessibilityEvent(this, event);
    }

    private void changeFocus(int id) {
        if (focused == id) return;
        int before = focused;
        focused = id;
        if (before != NONE) sendNodeEvent(before, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED);
        if (id != NONE) sendNodeEvent(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED);
    }

    private void changeHover(int id) {
        if (hovered == id) return;
        int before = hovered;
        hovered = id;
        if (id != NONE) sendNodeEvent(id, AccessibilityEvent.TYPE_VIEW_HOVER_ENTER);
        if (before != NONE) sendNodeEvent(before, AccessibilityEvent.TYPE_VIEW_HOVER_EXIT);
    }

    @Override public boolean dispatchHoverEvent(MotionEvent event) {
        if (!ready() || !manager.isTouchExplorationEnabled()) return super.dispatchHoverEvent(event);
        int before = hovered;
        int id = NONE;
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_HOVER_ENTER || action == MotionEvent.ACTION_HOVER_MOVE) {
            for (Node node : nodes.values()) {
                if (node.bounds.contains((int)event.getX(), (int)event.getY())) id = node.id;
            }
        }
        changeHover(id);
        return id != NONE || before != NONE || super.dispatchHoverEvent(event);
    }

    @Override public AccessibilityNodeProvider getAccessibilityNodeProvider() { return provider; }

    private final class Provider extends AccessibilityNodeProvider {
        @Override public AccessibilityNodeInfo createAccessibilityNodeInfo(int id) {
            if (id == HOST_VIEW_ID) {
                AccessibilityNodeInfo info = AccessibilityNodeInfo.obtain(CanvasAccessibility.this);
                onInitializeAccessibilityNodeInfo(info);
                if (ready()) for (int child : nodes.keySet()) info.addChild(CanvasAccessibility.this, child);
                return info;
            }
            Node node = nodes.get(id);
            if (node == null || !ready()) return null;
            AccessibilityNodeInfo info = AccessibilityNodeInfo.obtain();
            info.setSource(CanvasAccessibility.this, id);
            info.setParent(CanvasAccessibility.this);
            info.setClassName(Button.class.getName());
            info.setPackageName(getContext().getPackageName());
            info.setText(node.label);
            info.setEnabled(node.enabled());
            info.setSelected(node.selected());
            info.setFocusable(true);
            info.setVisibleToUser(true);
            info.setBoundsInParent(node.bounds);
            Rect screen = new Rect(node.bounds);
            int[] origin = new int[2];
            getLocationOnScreen(origin);
            screen.offset(origin[0], origin[1]);
            info.setBoundsInScreen(screen);
            info.setAccessibilityFocused(focused == id);
            info.addAction(focused == id ? AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS :
                AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS);
            info.setClickable(node.enabled());
            if (node.enabled()) info.addAction(AccessibilityNodeInfo.ACTION_CLICK);
            return info;
        }

        @Override public AccessibilityNodeInfo findFocus(int focus) {
            return focus == AccessibilityNodeInfo.FOCUS_ACCESSIBILITY && focused != NONE ?
                createAccessibilityNodeInfo(focused) : null;
        }

        @Override public List<AccessibilityNodeInfo> findAccessibilityNodeInfosByText(String text, int id) {
            if (text == null || !ready()) return Collections.emptyList();
            List<AccessibilityNodeInfo> result = new ArrayList<>();
            String lower = text.toLowerCase(Locale.ROOT);
            for (Node node : nodes.values()) {
                if ((id == HOST_VIEW_ID || id == node.id) && node.label.toLowerCase(Locale.ROOT).contains(lower)) {
                    AccessibilityNodeInfo info = createAccessibilityNodeInfo(node.id);
                    if (info != null) result.add(info);
                }
            }
            return result;
        }

        @Override public boolean performAction(int id, int action, Bundle args) {
            if (id == HOST_VIEW_ID) return performAccessibilityAction(action, args);
            Node node = nodes.get(id);
            if (node == null || !ready()) return false;
            if (action == AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS && focused != id &&
                    manager.isTouchExplorationEnabled()) {
                changeFocus(id);
                return true;
            }
            if (action == AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS && focused == id) {
                changeFocus(NONE);
                return true;
            }
            if (action == AccessibilityNodeInfo.ACTION_CLICK && node.enabled() && nativeClick(epoch, context, id)) {
                sendNodeEvent(id, AccessibilityEvent.TYPE_VIEW_CLICKED);
                return true;
            }
            return false;
        }
    }
}
