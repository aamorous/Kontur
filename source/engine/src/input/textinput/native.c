#include "native.h"
#include <string.h>
static uint32_t kt_text_next_owner;
static const char *(*kt_clipboard_read)(void);
static void (*kt_clipboard_write)(const char *);
static void (*kt_keyboard)(int);

void kt_text_bind(const char *(*read_clipboard)(void), void (*write_clipboard)(const char *), void (*keyboard)(int)) {
    kt_clipboard_read = read_clipboard;
    kt_clipboard_write = write_clipboard;
    kt_keyboard = keyboard;
}

const char *kt_text_clipboard(void) {
    return kt_clipboard_read ? kt_clipboard_read() : NULL;
}

void kt_text_copy(const char *text) {
    if (kt_clipboard_write)
        kt_clipboard_write(text);
}

uint32_t kt_text_owner(void) {
    return __atomic_add_fetch(&kt_text_next_owner, 1, __ATOMIC_RELAXED);
}
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
EM_JS(void,kt_text_begin,(uint32_t owner),{
    let st=Module.konturText;
    if(!st){
        st=Module.konturText={groups:new Map(),active:0,index:-1,changed:false,submitted:false,closed:false};
        st.units=(s,n)=>Array.from(s).slice(0,n).join('').length;
        st.chars=(s,n)=>Array.from(s.slice(0,n)).length;
        st.wake=()=>{
            const c=Module.canvas;if(!c)return;
            const r=c.getBoundingClientRect();c.dispatchEvent(new MouseEvent('mousemove',{clientX:st.x||r.left,clientY:st.y||r.top,bubbles:true}));
        };
        st.make=(group,index,multiline=false)=>{
            const e=document.createElement(multiline?'textarea':'input');if(!multiline)e.type='text';e.autocomplete='off';e.spellcheck=false;
            e.setAttribute('autocapitalize','off');e.setAttribute('autocorrect','off');e.setAttribute('enterkeyhint','done');e.setAttribute('aria-label','Text field');
            e.style.cssText='position:fixed;box-sizing:border-box;border:0;margin:0;padding:6px;font-size:16px;opacity:0.01;background:transparent;color:transparent;caret-color:transparent;z-index:3;';
            e.addEventListener('pointerdown',ev=>{st.x=ev.clientX;st.y=ev.clientY;ev.stopPropagation();});
            e.addEventListener('pointerup',ev=>ev.stopPropagation());
            e.addEventListener('keydown',ev=>{ev.stopPropagation();if(ev.key==='Enter'&&!multiline&&!ev.isComposing){st.submitted=true;ev.preventDefault();st.wake();}if(ev.key==='Escape'){st.closed=true;e.blur();st.wake();}});
            e.addEventListener('keyup',ev=>ev.stopPropagation());e.addEventListener('keypress',ev=>ev.stopPropagation());
            e.addEventListener('compositionstart',()=>{e.composing=true;});
            e.addEventListener('compositionend',()=>{e.composing=false;st.changed=true;st.wake();});
            e.addEventListener('focus',()=>{st.active=group;st.index=index;st.closed=false;st.wake();});
            e.addEventListener('blur',()=>{if(st.active===group&&st.index===index){st.closed=true;st.wake();}});
            e.addEventListener('input',()=>{
                if(lengthBytesUTF8(e.value)>e.capacity){e.value=e.sent;return;}
                if(!e.composing){st.changed=true;st.wake();}
            });
            e.addEventListener('select',()=>{if(st.active===group&&st.index===index&&!e.composing){st.changed=true;st.wake();}});
            document.body.appendChild(e);return e;
        };
    }
    let g=st.groups.get(owner);if(!g){g=[];st.groups.set(owner,g);}for(const e of g)if(e)e.seen=false;
});
EM_JS(void,kt_text_field,(uint32_t owner,int index,float x,float y,float w,float h,float top,float right,float bottom,float left,const unsigned char *value,int length,int capacity,int readonly),{
    const st=Module.konturText,c=Module.canvas;if(!st||!c)return;
    const group=st.groups.get(owner);let e=group[index];if(!e)e=group[index]=st.make(owner,index);
    e.seen=true;e.capacity=capacity;e.readOnly=!!readonly;
    const r=c.getBoundingClientRect(),s=e.style;
    s.display=w>0&&h>0?'block':'none';s.left=(r.left+x*r.width)+'px';s.top=(r.top+y*r.height)+'px';s.width=(w*r.width)+'px';s.height=(h*r.height)+'px';
    s.clipPath='inset('+(top*r.height)+'px '+(right*r.width)+'px '+(bottom*r.height)+'px '+(left*r.width)+'px)';
    const text=UTF8ToString(value,length);
    if(e.sent!==text&&!(document.activeElement===e&&(st.changed||e.composing))){e.value=text;e.sent=text;}
});
EM_JS(void,kt_text_end,(uint32_t owner),{
    const st=Module.konturText;if(!st)return;for(const e of st.groups.get(owner)||[])if(e&&!e.seen){e.style.display='none';if(document.activeElement===e)e.blur();}
});
EM_JS(void,kt_text_focus,(uint32_t owner,int index,const unsigned char *value,int length,int caret,int anchor,int limit,int readonly,int multiline,int secret,int auto_indent,int refresh),{
    const st=Module.konturText;if(!st)return;const g=st.groups.get(owner);let e=g&&g[index];if(!e)return;
    if((e.tagName==='TEXTAREA')!==!!multiline){
        const old=e;e=g[index]=st.make(owner,index,!!multiline);e.style.cssText=old.style.cssText;
        e.capacity=limit;e.readOnly=!!readonly;e.seen=old.seen;old.remove();
    }
    if(refresh||document.activeElement!==e){st.active=owner;st.index=index;e.value=e.sent=UTF8ToString(value,length);e.focus({preventScroll:true});const a=st.units(e.value,anchor),b=st.units(e.value,caret);e.setSelectionRange(Math.min(a,b),Math.max(a,b),b<a?'backward':'forward');}
});
EM_JS(int,kt_text_poll,(uint32_t owner,char *out,int capacity,int *state),{
    const st=Module.konturText;if(!st||st.active!==owner)return 0;
    const g=st.groups.get(owner),e=g&&g[st.index];if(!e)return 0;
    const p=state>>2;HEAP32[p]=st.index;
    if(e.composing)return 1;
    const from=st.chars(e.value,e.selectionStart||0),to=st.chars(e.value,e.selectionEnd||0),back=e.selectionDirection==='backward';
    HEAP32[p+1]=back?from:to;HEAP32[p+2]=back?to:from;
    let flags=1;
    if(st.changed){HEAP32[p+3]=stringToUTF8(e.value,out,capacity);e.sent=e.value;flags|=2;st.changed=false;}
    if(st.submitted){flags|=4;st.submitted=false;}
    if(st.closed){flags|=8;st.closed=false;st.active=0;}
    return flags;
});
EM_JS(void,kt_text_selection,(uint32_t owner,int caret,int anchor),{
    const st=Module.konturText;if(!st||st.active!==owner)return;const e=st.groups.get(owner)[st.index];if(e.composing)return;
    const a=st.units(e.value,anchor),b=st.units(e.value,caret);if(e.selectionStart!==Math.min(a,b)||e.selectionEnd!==Math.max(a,b))e.setSelectionRange(Math.min(a,b),Math.max(a,b),b<a?'backward':'forward');
});
EM_JS(void,kt_text_close,(uint32_t owner),{
    const st=Module.konturText;if(!st||st.active!==owner)return;const e=st.groups.get(owner)[st.index];st.active=0;e.blur();
});
EM_JS(int,kt_text_cover,(uint32_t owner),{
    const st=Module.konturText,v=window.visualViewport,c=Module.canvas;
    if(!st||st.active!==owner||!v||!c)return 0;
    return Math.max(0,c.getBoundingClientRect().bottom-v.offsetTop-v.height)*c.height/c.getBoundingClientRect().height;
});
#elif defined(__ANDROID__)
#include "../../../platform/window/window.h"
#include "../../../platform/android/jni.h"
#include "../../internal/platform/bootstrap.h"
#include <android/input.h>
static uint32_t kt_owner, kt_cover_owner;
static int kt_index = -1;
static int kt_mode;
static int kt_limit;

static ANativeActivity *kt_activity(void) {
    return (ANativeActivity *)wnd_android_get_native_activity();
}

static int kt_text_android_event(const void *raw) {
    const AInputEvent *event = (const AInputEvent *)raw;
    if (!kt_owner || !kt_activity() || AInputEvent_getType(event) != AINPUT_EVENT_TYPE_KEY)
        return 0;
    int source = AInputEvent_getSource(event), code = AKeyEvent_getKeyCode(event);
    if ((source & AINPUT_SOURCE_GAMEPAD) == AINPUT_SOURCE_GAMEPAD || code == AKEYCODE_BACK)
        return 0;
    engine_android_text_key(kt_activity(), AKeyEvent_getAction(event), code, AKeyEvent_getMetaState(event));
    return 1;
}

void kt_text_relay(uint32_t owner, int index, int multiline, int secret) {
    ANativeActivity *activity = kt_activity();
    int mode = 16 | (multiline << 1) | (secret << 2);
    if (!activity || !ke_add_input_filter(kt_text_android_event)) return;
    if (kt_owner == owner && kt_index == index && kt_mode == mode) return;
    kt_cover_owner = kt_owner = owner;
    kt_index = index;
    kt_mode = mode;
    engine_android_text_relay(activity, multiline, secret);
}

void kt_text_begin(uint32_t owner) {
    (void)owner;
}

void kt_text_field(uint32_t owner, int index, float x, float y, float w, float h, float top, float right, float bottom, float left, const unsigned char *value, int length, int capacity, int readonly) {
    (void)owner;
    (void)index;
    (void)x;
    (void)y;
    (void)w;
    (void)h;
    (void)top;
    (void)right;
    (void)bottom;
    (void)left;
    (void)value;
    (void)length;
    (void)capacity;
    (void)readonly;
}

void kt_text_end(uint32_t owner) {
    (void)owner;
}

void kt_text_focus(uint32_t owner, int index, const unsigned char *value, int length, int caret, int anchor, int limit, int readonly, int multiline, int secret, int auto_indent, int refresh) {
    ANativeActivity *activity = kt_activity();
    if (!activity)
        return;
    if (!ke_add_input_filter(kt_text_android_event))
        return;
    int mode = readonly | (multiline << 1) | (secret << 2) | (auto_indent << 3);
    if (refresh || kt_owner != owner || kt_index != index || kt_limit != limit || kt_mode != mode) {
        if (!engine_android_text_show(activity, value, length, caret, anchor, limit, readonly, multiline, secret, auto_indent)) {
            // Never publish deltas from the previous document as edits
            // for a field that could not be sent to Android.
            kt_cover_owner = kt_owner = 0;
            kt_index = -1;
            return;
        }
        kt_cover_owner = kt_owner = owner;
        kt_index = index;
        kt_mode = mode;
        kt_limit = limit;
    }
}

int kt_text_poll(uint32_t owner, char *out, int capacity, int *state) {
    if (kt_owner != owner || !kt_activity())
        return 0;
    int edit[4], flags = engine_android_text_take(kt_activity(), out, capacity, edit);
    state[0] = kt_index;
    if (flags < 0)
        return 1;
    state[1] = edit[2];
    state[2] = edit[3];
    state[3] = (int)strlen(out);
    state[4] = edit[0];
    state[5] = edit[1];
    return 1 | (edit[0] >= 0 ? 2 | 16 : 0) | (flags & 1 ? 4 : 0) | (flags & 2 ? 8 : 0);
}

void kt_text_selection(uint32_t owner, int caret, int anchor) {
    if (kt_owner == owner && kt_activity())
        engine_android_text_caret(kt_activity(), caret, anchor);
}

void kt_text_close(uint32_t owner) {
    if (kt_owner == owner) {
        if (kt_activity())
            engine_android_text_hide(kt_activity());
        kt_owner = 0;
        kt_index = -1;
    }
}

int kt_text_cover(uint32_t owner) {
    return kt_cover_owner == owner && kt_activity() ? engine_android_keyboard(kt_activity()) : 0;
}

int kt_text_keyboard_active(uint32_t owner) {
    ANativeActivity *activity = kt_activity();
    return kt_cover_owner == owner && activity && engine_android_keyboard_active(activity);
}
#else
void kt_text_begin(uint32_t owner) {
    (void)owner;
}

void kt_text_field(uint32_t owner, int index, float x, float y, float w, float h, float top, float right, float bottom, float left, const unsigned char *value, int length, int capacity, int readonly) {
    (void)owner;
    (void)index;
    (void)x;
    (void)y;
    (void)w;
    (void)h;
    (void)top;
    (void)right;
    (void)bottom;
    (void)left;
    (void)value;
    (void)length;
    (void)capacity;
    (void)readonly;
}

void kt_text_end(uint32_t owner) {
    (void)owner;
}

void kt_text_focus(uint32_t owner, int index, const unsigned char *value, int length, int caret, int anchor, int limit, int readonly, int multiline, int secret, int auto_indent, int refresh) {
    (void)owner;
    (void)index;
    (void)value;
    (void)length;
    (void)caret;
    (void)anchor;
    (void)limit;
    (void)multiline;
    (void)secret;
    (void)refresh;
    (void)auto_indent;
    (void)readonly;
    if (kt_keyboard)
        kt_keyboard(readonly ? 0 : 1);
}

int kt_text_poll(uint32_t owner, char *out, int capacity, int *state) {
    (void)owner;
    (void)out;
    (void)capacity;
    (void)state;
    return 0;
}

void kt_text_selection(uint32_t owner, int caret, int anchor) {
    (void)owner;
    (void)caret;
    (void)anchor;
}

void kt_text_close(uint32_t owner) {
    (void)owner;
    if (kt_keyboard)
        kt_keyboard(0);
}

int kt_text_cover(uint32_t owner) {
    (void)owner;
    return 0;
}
#endif

#ifdef __EMSCRIPTEN__
EM_JS(void,kt_text_destroy,(uint32_t owner),{
    const st=Module.konturText;if(!st)return;
    if(st.active===owner)st.active=0;
    for(const e of st.groups.get(owner)||[])if(e)e.remove();st.groups.delete(owner);
});
#else
void kt_text_destroy(uint32_t owner) {
    kt_text_close(owner);
}
#endif

void kt_text_menu(uint32_t owner, float x, float y, float w, float h) {
#ifdef __ANDROID__
    if (kt_owner == owner && kt_activity())
        engine_android_text_menu(kt_activity(), (int)(x * wnd_width()), (int)(y * wnd_height()), (int)(w * wnd_width()), (int)(h * wnd_height()));
#else
    (void)owner;
    (void)x;
    (void)y;
    (void)w;
    (void)h;
#endif
}
