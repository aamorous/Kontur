package engine;

import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;

/** Guard the JNI descriptors used by ke_edit_value in the default launcher.
 * Run with the launcher classes and Android SDK jar, without loading libmain.
 */
public final class ValuePromptTest {
    private ValuePromptTest() {}

    private static void method(Class<?> host, String name, boolean callback, Class<?>... args)
            throws NoSuchMethodException {
        Method found = host.getDeclaredMethod(name, args);
        assert found.getReturnType() == void.class;
        assert !Modifier.isStatic(found.getModifiers());
        assert Modifier.isNative(found.getModifiers()) == callback;
        assert callback || Modifier.isPublic(found.getModifiers());
    }

    public static void main(String[] args) throws ReflectiveOperationException {
        Class<?> host = Class.forName("org.kontur.qet.kengine.Main", false, ValuePromptTest.class.getClassLoader());
        method(host, "requestText", false);
        method(host, "requestValue", false, byte[].class, byte[].class, int.class, int.class, int.class);
        method(host, "nativeText", true, byte[].class);
        method(host, "nativeEdited", true, int.class, boolean.class, byte[].class);
        TextBox.PromptInput server = new TextBox.PromptInput(1 | 16);
        assert server.address && !server.secret && !server.multiline;
        assert (server.type & InputType.TYPE_MASK_VARIATION) == InputType.TYPE_TEXT_VARIATION_URI;
        assert (server.type & InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) != 0;
        assert (server.options & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) != 0;
        assert (server.options & EditorInfo.IME_MASK_ACTION) == EditorInfo.IME_ACTION_DONE;
        TextBox.PromptInput key = new TextBox.PromptInput(1 | 8 | 16);
        assert key.secret && !key.address;
        assert (key.type & InputType.TYPE_MASK_VARIATION) == InputType.TYPE_TEXT_VARIATION_PASSWORD;
        assert (key.options & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) != 0;
        assert new TextBox.PromptInput(1).type == InputType.TYPE_CLASS_TEXT;
        assert (new TextBox.PromptInput(2).type & InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_NUMBER;
        assert (new TextBox.PromptInput(4).options & EditorInfo.IME_MASK_ACTION) == EditorInfo.IME_ACTION_NONE;
    }
}
