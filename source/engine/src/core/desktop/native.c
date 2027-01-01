/* OS boundary only. Kontur owns rendering, search, MRU, selection, protocols,
   editor state and terminal emulation. Buffers are copied by the Kontur API. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
/* MinGW's stdint.h already selects the SDK version. Set it before native.h
   so winuser.h exposes GetDpiForWindow on the supported Windows 10+ target. */
#if defined(_WIN32) && !defined(_WIN32_WINNT)
#define _WIN32_WINNT 0x0A00
#endif
#include "native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
static char kd_failure[512], kd_buffer[262145];
static int kd_bytes;
const char *kd_error(void) { return kd_failure; }
int kd_read_size(void) { return kd_bytes; }
static void kd_fail(const char *text) { snprintf(kd_failure,sizeof kd_failure,"%s",text); }
static unsigned char *kd_image;
static int kd_image_bytes;
int kd_clipboard_image_size(void) { return kd_image_bytes; }
#ifdef _WIN32
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <commdlg.h>
#include <dwmapi.h>
#include <userenv.h>
#include <wchar.h>
typedef HRESULT (WINAPI *KD_CREATE_PTY)(COORD,HANDLE,HANDLE,DWORD,HANDLE*);
typedef HRESULT (WINAPI *KD_RESIZE_PTY)(HANDLE,COORD);
typedef void (WINAPI *KD_CLOSE_PTY)(HANDLE);
static KD_CREATE_PTY create_pty;
static KD_RESIZE_PTY resize_pty;
static KD_CLOSE_PTY close_pty;
typedef struct { HANDLE process,input,output,errors,pty,job; } KD_Process;
static KD_Process processes[128];
static HWND own_window;
static WNDPROC original_proc;
static int borderless_window, frame_enabled, rounded_frame, frame_active;
static COLORREF active_border, inactive_border;
enum { KD_NO_BLUR, KD_ACRYLIC, KD_ACCENT_BLUR };
static int kd_backdrop;
static int fallback_radius, region_width, region_height, region_diameter, setting_region;
/* Only use a region when native rounding is unavailable. DWM needs an
   unshaped HWND on Windows 11 to render antialiased corners and a shadow. */
static void kd_corner_region(int radius) {
    if(!own_window || setting_region || (!radius && !region_diameter))return;
    RECT rect;
    if(!GetWindowRect(own_window,&rect) || (radius && IsIconic(own_window)))return;
    int w=rect.right-rect.left,h=rect.bottom-rect.top;
    int diameter=MulDiv(radius*2,(int)GetDpiForWindow(own_window),96);
    if(w==region_width && h==region_height && diameter==region_diameter)return;
    HRGN region=NULL;
    if(diameter>0){
        region=CreateRoundRectRgn(0,0,w+1,h+1,diameter,diameter);
        if(!region)return;
    }
    setting_region=1;
    if(SetWindowRgn(own_window,region,TRUE)){
        region_width=w;region_height=h;region_diameter=diameter;
    }else if(region)DeleteObject(region); /* Windows owns the region on success. */
    setting_region=0;
}
static int kd_fullscreen_style(void) {
    return borderless_window && !(GetWindowLongPtrW(own_window,GWL_STYLE)&WS_THICKFRAME);
}
static void kd_apply_frame(void) {
    if(!own_window || !frame_enabled)return;
    BOOL dark=TRUE;
    if(FAILED(DwmSetWindowAttribute(own_window,(DWORD)20,&dark,sizeof dark)))
        DwmSetWindowAttribute(own_window,(DWORD)19,&dark,sizeof dark);
    // Numeric attributes keep Windows 10 SDKs compatible; unsupported attributes
    // simply leave the OS default frame on Windows 10.
    DWORD corners=rounded_frame && !IsZoomed(own_window) && !kd_fullscreen_style()?2:1;
    COLORREF color=kd_fullscreen_style()?0xfffffffe:(frame_active?active_border:inactive_border);
    HRESULT corner_result=DwmSetWindowAttribute(own_window,(DWORD)33,&corners,sizeof corners);
    DwmSetWindowAttribute(own_window,(DWORD)34,&color,sizeof color);
    /* Some desktop implementations accept the preference but expose no
       compositor attributes. Never override a working Win11 frame. */
    DWORD thickness=0;
    int fallback=fallback_radius && corners==2 && (FAILED(corner_result) ||
        DwmGetWindowAttribute(own_window,(DWORD)37,&thickness,sizeof thickness)==E_NOTIMPL);
    kd_corner_region(fallback?fallback_radius:0);
    MARGINS margin=kd_fullscreen_style()?(MARGINS){0,0,0,0}:(MARGINS){1,1,1,1};
    if(kd_backdrop)margin=(MARGINS){-1,-1,-1,-1};
    DwmExtendFrameIntoClientArea(own_window,&margin);
}
/* Windows 10 lacks DWMWA_SYSTEMBACKDROP_TYPE. Its optional compositor
   accent is resolved at runtime so unsupported systems retain opacity. */
static int kd_accent_blur(int enabled) {
    struct KD_AccentPolicy { int state, flags; DWORD color; int animation; };
    struct KD_Attribute { int attribute; void *data; SIZE_T size; };
    typedef BOOL (WINAPI *SetAttribute)(HWND, struct KD_Attribute *);
    HMODULE user=GetModuleHandleW(L"user32.dll");
    SetAttribute apply=user?(SetAttribute)(void *)GetProcAddress(user,"SetWindowCompositionAttribute"):NULL;
    if(!apply)return 0;
    struct KD_AccentPolicy policy={enabled?3:0,0,0,0}; /* ACCENT_ENABLE_BLURBEHIND */
    struct KD_Attribute data={19,&policy,sizeof policy}; /* WCA_ACCENT_POLICY */
    return apply(own_window,&data)!=FALSE;
}
static int kd_blur_available(void) {
    BOOL composition=FALSE;
    if(FAILED(DwmIsCompositionEnabled(&composition))||!composition)return 0;
    HIGHCONTRASTW high={sizeof high,0,NULL};
    if(SystemParametersInfoW(SPI_GETHIGHCONTRAST,sizeof high,&high,0) && (high.dwFlags&HCF_HIGHCONTRASTON))return 0;
    DWORD enabled=1,bytes=sizeof enabled;
    if(RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
        L"EnableTransparency",RRF_RT_REG_DWORD,NULL,&enabled,&bytes)==ERROR_SUCCESS && !enabled)return 0;
    HDC dc=GetDC(own_window);
    if(!dc)return 0;
    PIXELFORMATDESCRIPTOR format={0};
    int index=GetPixelFormat(dc);
    int rgba=index>0 && DescribePixelFormat(dc,index,sizeof format,&format) && format.cAlphaBits>=8;
    ReleaseDC(own_window,dc);
    return rgba;
}
int kd_backdrop_blur(int enabled) {
    if(!own_window)return 0;
    if(!enabled){
        if(!kd_backdrop)return 0;
        if(kd_backdrop==KD_ACRYLIC){
            DWORD none=1; /* DWMSBT_NONE */
            DwmSetWindowAttribute(own_window,38,&none,sizeof none);
        }else kd_accent_blur(0);
        kd_backdrop=KD_NO_BLUR;
        kd_apply_frame();
        return 0;
    }
    if(kd_backdrop)return 1;
    if(!frame_enabled || (GetWindowLongPtrW(own_window,GWL_EXSTYLE)&WS_EX_LAYERED) || !kd_blur_available())return 0;
    MARGINS full={-1,-1,-1,-1};
    if(FAILED(DwmExtendFrameIntoClientArea(own_window,&full)))return 0;
    DWORD acrylic=3; /* DWMSBT_TRANSIENTWINDOW, Windows 11 22H2 and newer */
    if(SUCCEEDED(DwmSetWindowAttribute(own_window,38,&acrylic,sizeof acrylic)))kd_backdrop=KD_ACRYLIC;
    else if(kd_accent_blur(1))kd_backdrop=KD_ACCENT_BLUR;
    if(!kd_backdrop)kd_apply_frame();
    return kd_backdrop!=KD_NO_BLUR;
}
static HHOOK keyboard_hook;
static int hook_mode, key_queue[256], flag_queue[256], queue_read,queue_write,last_flags;
static int tray_on;
static HANDLE instance_mutex;
static wchar_t *kd_wide(const char *text) {
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,-1,NULL,0);
    if (!n) return NULL;
    wchar_t *p=calloc((size_t)n,sizeof *p);
    if(p) MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,-1,p,n);
    return p;
}
static char *kd_utf8(const wchar_t *text) {
    int n=WideCharToMultiByte(CP_UTF8,0,text,-1,NULL,0,NULL,NULL);
    char *p=calloc((size_t)n+1,1);
    if(p) WideCharToMultiByte(CP_UTF8,0,text,-1,p,n,NULL,NULL);
    return p;
}
static void kd_refresh_environment(void) {
    HANDLE token=NULL; void *block=NULL;
    if(OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY|TOKEN_DUPLICATE,&token)) {
        if(CreateEnvironmentBlock(&block,token,FALSE)) {
            for(wchar_t *p=block;*p;p+=wcslen(p)+1) {
                wchar_t *eq=wcschr(p,L'=');
                if(eq && eq!=p) { *eq=0; SetEnvironmentVariableW(p,eq+1); *eq=L'='; }
            }
            DestroyEnvironmentBlock(block);
        }
        CloseHandle(token);
    }
}
static void kd_release(KD_Process *p) {
    if(p->job) { CloseHandle(p->job); p->job=NULL; }
    if(p->process) { if(WaitForSingleObject(p->process,0)==WAIT_TIMEOUT) TerminateProcess(p->process,1); WaitForSingleObject(p->process,1000); CloseHandle(p->process); }
    if(p->input) CloseHandle(p->input);
    if(p->output) CloseHandle(p->output);
    if(p->errors) CloseHandle(p->errors);
    if(p->pty && close_pty) close_pty(p->pty);
    memset(p,0,sizeof *p);
}
static wchar_t *kd_command(const char *blob,int length) {
    wchar_t *out=calloc((size_t)length*4+1024,sizeof *out); if(!out)return NULL;
    size_t at=0;
    for(int offset=0;offset<length;) {
        const char *arg=blob+offset; size_t bytes=strnlen(arg,(size_t)(length-offset));
        if(bytes==(size_t)(length-offset)) { free(out); return NULL; }
        offset+=(int)bytes+1; wchar_t *w=kd_wide(arg);if(!w){free(out);return NULL;}
        if(at)out[at++]=L' ';out[at++]=L'"';
        size_t slash=0;
        for(size_t i=0;;i++) {
            wchar_t ch=w[i];
            if(ch==L'\\'){slash++;continue;}
            if(ch==L'"'||!ch) { for(size_t k=0;k<slash*2;k++)out[at++]=L'\\'; if(ch==L'"')out[at++]=L'\\'; }
            else for(size_t k=0;k<slash;k++)out[at++]=L'\\';
            slash=0;if(!ch)break;out[at++]=ch;
        }
        out[at++]=L'"';free(w);
    }
    return out;
}
int kd_spawn(const char *args,int length,const char *cwd,int terminal,int cols,int rows) {
    int id;for(id=1;id<128 && processes[id].process;id++) {}if(id==128){kd_fail("Too many child processes");return 0;}
    kd_refresh_environment();
    HMODULE kernel=GetModuleHandleW(L"kernel32.dll");
    create_pty=(KD_CREATE_PTY)GetProcAddress(kernel,"CreatePseudoConsole");
    resize_pty=(KD_RESIZE_PTY)GetProcAddress(kernel,"ResizePseudoConsole");
    close_pty=(KD_CLOSE_PTY)GetProcAddress(kernel,"ClosePseudoConsole");
    SECURITY_ATTRIBUTES sa={sizeof sa,NULL,TRUE};
    HANDLE in_r=NULL,in_w=NULL,out_r=NULL,out_w=NULL,err_r=NULL,err_w=NULL,console=NULL;
    wchar_t *command=kd_command(args,length),*dir=kd_wide(cwd);int result=0;
    if(command) {
        wchar_t resolved[32768]; wchar_t *first=kd_wide(args);
        int batch=0;
        if(first){
            const wchar_t *extension=PathFindExtensionW(first);
            batch=_wcsicmp(extension,L".cmd")==0||_wcsicmp(extension,L".bat")==0;
            /* SearchPath ignores lpExtension for names already ending in .exe.
               Never treat a successfully resolved executable as a batch file. */
            if(!*extension&&!SearchPathW(NULL,first,L".exe",32768,resolved,NULL)){
                DWORD found=SearchPathW(NULL,first,L".cmd",32768,resolved,NULL);
                if(!found)found=SearchPathW(NULL,first,L".bat",32768,resolved,NULL);
                if(found&&found<32768){extension=PathFindExtensionW(resolved);batch=_wcsicmp(extension,L".cmd")==0||_wcsicmp(extension,L".bat")==0;}
            }
        }
        if(batch) {
            size_t n=wcslen(command);wchar_t *wrapped=calloc(n*2+128,sizeof *wrapped);
            if(wrapped){wcscpy(wrapped,L"cmd.exe /d /v:off /s /c \"");size_t at=wcslen(wrapped);
                for(size_t j=0;j<n;j++){if(command[j]==L'%'){wrapped[at++]=L'%';}wrapped[at++]=command[j];}
                wrapped[at++]=L'"';wrapped[at]=0;free(command);command=wrapped;
            }
        }
        free(first);
    }
    STARTUPINFOEXW start;memset(&start,0,sizeof start);start.StartupInfo.cb=sizeof start;
    PROCESS_INFORMATION child;memset(&child,0,sizeof child);int attributes_ready=0;
    if(!command || !CreatePipe(&in_r,&in_w,&sa,0) || !CreatePipe(&out_r,&out_w,&sa,0))goto done;
    SetHandleInformation(in_w,HANDLE_FLAG_INHERIT,0);SetHandleInformation(out_r,HANDLE_FLAG_INHERIT,0);
    DWORD flags=CREATE_UNICODE_ENVIRONMENT|CREATE_NO_WINDOW|CREATE_SUSPENDED;
    BOOL inherit=TRUE;
    if(terminal) {
        if(!create_pty || FAILED(create_pty((COORD){(SHORT)cols,(SHORT)rows},in_r,out_w,0,&console))) {kd_fail("ConPTY requires Windows 10 1809 or newer");goto done;}
        SIZE_T bytes=0;InitializeProcThreadAttributeList(NULL,1,0,&bytes);
        start.lpAttributeList=malloc(bytes);if(!start.lpAttributeList)goto done;
        if(!InitializeProcThreadAttributeList(start.lpAttributeList,1,0,&bytes))goto done;attributes_ready=1;
        if(!UpdateProcThreadAttribute(start.lpAttributeList,0,(DWORD_PTR)0x00020016,console,sizeof console,NULL,NULL))goto done;
        flags|=EXTENDED_STARTUPINFO_PRESENT;inherit=FALSE;
    } else {
        if(!CreatePipe(&err_r,&err_w,&sa,0))goto done;
        SetHandleInformation(err_r,HANDLE_FLAG_INHERIT,0);
        start.StartupInfo.cb=sizeof(STARTUPINFOW);start.StartupInfo.dwFlags=STARTF_USESTDHANDLES;
        start.StartupInfo.hStdInput=in_r;start.StartupInfo.hStdOutput=out_w;start.StartupInfo.hStdError=err_w;
    }
    if(!CreateProcessW(NULL,command,NULL,NULL,inherit,flags,NULL,(dir&&*dir)?dir:NULL,&start.StartupInfo,&child)) {
        snprintf(kd_failure,sizeof kd_failure,"CreateProcess failed (%lu): %s",GetLastError(),args);goto done;
    }
    HANDLE job=CreateJobObjectW(NULL,NULL);
    if(job) {
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits;memset(&limits,0,sizeof limits);
        limits.BasicLimitInformation.LimitFlags=JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if(!SetInformationJobObject(job,JobObjectExtendedLimitInformation,&limits,sizeof limits)||!AssignProcessToJobObject(job,child.hProcess)){CloseHandle(job);job=NULL;}
    }
    ResumeThread(child.hThread);CloseHandle(child.hThread);
    processes[id]=(KD_Process){child.hProcess,in_w,out_r,err_r,console,job};in_w=out_r=err_r=console=NULL;result=id;
done:
    if(start.lpAttributeList){if(attributes_ready)DeleteProcThreadAttributeList(start.lpAttributeList);free(start.lpAttributeList);}
    if(in_r)CloseHandle(in_r);if(in_w)CloseHandle(in_w);if(out_r)CloseHandle(out_r);if(out_w)CloseHandle(out_w);
    if(err_r)CloseHandle(err_r);if(err_w)CloseHandle(err_w);if(console&&close_pty)close_pty(console);
    free(command);free(dir);return result;
}
const char *kd_read(int id,int stream) {
    kd_bytes=0;kd_buffer[0]=0;if(id<1||id>=128)return kd_buffer;
    HANDLE pipe=stream?processes[id].errors:processes[id].output;DWORD available=0,read=0;
    if(pipe&&PeekNamedPipe(pipe,NULL,0,NULL,&available,NULL)&&available) {
        if(available>262144)available=262144;
        if(ReadFile(pipe,kd_buffer,available,&read,NULL)){kd_bytes=(int)read;kd_buffer[read]=0;}
    }
    return kd_buffer;
}
int kd_write(int id,const char *data,int size) { DWORD written=0;if(id<1||id>=128||size<0)return 0;return WriteFile(processes[id].input,data,(DWORD)size,&written,NULL)?(int)written:-1; }
int kd_resize(int id,int cols,int rows) {if(id<1||id>=128||!processes[id].pty||!resize_pty)return 0;return SUCCEEDED(resize_pty(processes[id].pty,(COORD){(SHORT)cols,(SHORT)rows}));}
int kd_status(int id) {DWORD code=0;if(id<1||id>=128||!processes[id].process)return -2;return GetExitCodeProcess(processes[id].process,&code)?(code==STILL_ACTIVE?-1:(int)code):-2;}
void kd_close(int id) {if(id>0&&id<128)kd_release(&processes[id]);}
static void kd_queue(int key,int flags) {int next=(queue_write+1)%256;if(next==queue_read)return;key_queue[queue_write]=key;flag_queue[queue_write]=flags;queue_write=next;}
/* Global bindings for the window manager: virtual key + modifiers (1 Alt, 2 Shift, 4 Ctrl, 8 Win).
   A matching key-down is swallowed and queued as 8192 + id. */
typedef struct {int vk,mods,id;} KD_Binding;
static KD_Binding bindings[256];static int binding_count;
static int kd_modifiers(int alt) {return (alt?1:0)|((GetAsyncKeyState(VK_SHIFT)&0x8000)?2:0)|((GetAsyncKeyState(VK_CONTROL)&0x8000)?4:0)|(((GetAsyncKeyState(VK_LWIN)|GetAsyncKeyState(VK_RWIN))&0x8000)?8:0);}
static void kd_dummy_key(void) {INPUT in[2];memset(in,0,sizeof in);in[0].type=in[1].type=INPUT_KEYBOARD;in[0].ki.wVk=in[1].ki.wVk=0xE8;in[1].ki.dwFlags=KEYEVENTF_KEYUP;SendInput(2,in,sizeof *in);}
static LRESULT CALLBACK kd_hook(int code,WPARAM w,LPARAM l) {
    if(code==HC_ACTION) {
        KBDLLHOOKSTRUCT *k=(KBDLLHOOKSTRUCT*)l;int down=w==WM_KEYDOWN||w==WM_SYSKEYDOWN;
        int alt=(k->flags&LLKHF_ALTDOWN)!=0;int key=(int)k->vkCode;
        /* A system key can arrive without LLKHF_ALTDOWN (e.g. Wine).
           Check the already held modifier, not the key being pressed. */
        if(!alt && (w==WM_SYSKEYDOWN || w==WM_SYSKEYUP))alt=(GetAsyncKeyState(VK_MENU)&0x8000)!=0;
        if(key==VK_MENU||key==VK_LMENU||key==VK_RMENU) {if(!down)kd_queue(VK_MENU,0);}
        if(alt&&key==VK_TAB) {if(down)hook_mode=1;if(down)kd_queue(key,1|8|((GetAsyncKeyState(VK_SHIFT)&0x8000)?4:0));return 1;}
        if(hook_mode&&(key==VK_ESCAPE||(alt&&key>='A'&&key<='Z'))) {if(down)kd_queue(key,1|(alt?8:0));return 1;}
        if(!hook_mode&&!(k->flags&LLKHF_INJECTED)) {
            int mods=kd_modifiers(alt);
            for(int i=0;i<binding_count;i++) if(bindings[i].vk==key&&bindings[i].mods==mods) {
                if(down){kd_queue(8192+bindings[i].id,1);if(mods&1)kd_dummy_key();}
                return 1;
            }
        }
    }
    return CallNextHookEx(keyboard_hook,code,w,l);
}
static LRESULT CALLBACK kd_proc(HWND h,UINT msg,WPARAM w,LPARAM l) {
    if(msg==WM_HOTKEY&&w==931){kd_queue(4096,1|8);return 0;}
    if(msg==WM_APP+931){if(l==WM_LBUTTONUP||l==WM_LBUTTONDBLCLK)kd_queue(4096,1);if(l==WM_RBUTTONUP)kd_queue(4097,1);return 0;}
    if(borderless_window && msg==WM_NCCALCSIZE) {
        RECT *r=w?&((NCCALCSIZE_PARAMS*)l)->rgrc[0]:(RECT*)l;
        if(!kd_fullscreen_style()) {
            if(IsZoomed(h)) {MONITORINFO mi={sizeof mi};if(GetMonitorInfoW(MonitorFromWindow(h,MONITOR_DEFAULTTONEAREST),&mi))*r=mi.rcWork;}
        }
        return 0;
    }
    if(borderless_window && msg==WM_NCHITTEST && !kd_fullscreen_style()) {
        if(!IsZoomed(h)) {
            RECT r;GetWindowRect(h,&r);POINT p={(short)LOWORD(l),(short)HIWORD(l)};
            int edge=MulDiv(6,(int)GetDpiForWindow(h),96);if(edge<1)edge=1;
            int left=p.x<r.left+edge,right=p.x>=r.right-edge,top=p.y<r.top+edge,bottom=p.y>=r.bottom-edge;
            if(top)return left?HTTOPLEFT:right?HTTOPRIGHT:HTTOP;
            if(bottom)return left?HTBOTTOMLEFT:right?HTBOTTOMRIGHT:HTBOTTOM;
            if(left)return HTLEFT;if(right)return HTRIGHT;
        }
        if(GetKeyState(VK_MENU)&0x8000)return HTCAPTION; // Alt+drag without a title bar.
        return HTCLIENT;
    }
    if(msg==WM_ACTIVATE){frame_active=LOWORD(w)!=WA_INACTIVE;kd_apply_frame();}
    if(msg==WM_SIZE || msg==WM_STYLECHANGED || msg==WM_DWMCOMPOSITIONCHANGED || msg==WM_THEMECHANGED)kd_apply_frame();
    return CallWindowProcW(original_proc,h,msg,w,l);
}
void kd_attach(void *window,void *display,int popup) {(void)display;own_window=(HWND)window;if(!own_window)return;original_proc=(WNDPROC)SetWindowLongPtrW(own_window,GWLP_WNDPROC,(LONG_PTR)kd_proc);
    if(popup){SetWindowLongPtrW(own_window,GWL_EXSTYLE,GetWindowLongPtrW(own_window,GWL_EXSTYLE)|WS_EX_TOOLWINDOW);ShowWindow(own_window,SW_HIDE);}
}
void kd_borderless(int maximize) {
    if(!own_window)return;
    RECT client;GetClientRect(own_window,&client);borderless_window=1;
    LONG_PTR style=WS_POPUP|WS_THICKFRAME|WS_SYSMENU|WS_MINIMIZEBOX|WS_MAXIMIZEBOX|WS_CLIPSIBLINGS|WS_CLIPCHILDREN;
    style|=GetWindowLongPtrW(own_window,GWL_STYLE)&WS_VISIBLE;
    SetWindowLongPtrW(own_window,GWL_STYLE,style);
    int border=0; /* the DWM border is drawn by Windows; no extra non-client pixel */
    SetWindowPos(own_window,NULL,0,0,client.right+border,client.bottom+border,SWP_NOMOVE|SWP_NOZORDER|SWP_NOACTIVATE|SWP_FRAMECHANGED);
    kd_apply_frame();if(maximize)ShowWindow(own_window,SW_MAXIMIZE);
}
static COLORREF kd_border_color(uint32_t rgb) {
    return rgb == 0xfffffffeu ? (COLORREF)rgb : RGB((rgb>>16)&255,(rgb>>8)&255,rgb&255);
}
void kd_frame(int rounded,uint32_t active,uint32_t inactive,int radius) {
    fallback_radius=radius<=0?0:radius>64?64:radius;
    frame_enabled=1;rounded_frame=rounded;frame_active=own_window && GetForegroundWindow()==own_window;
    active_border=kd_border_color(active);
    inactive_border=kd_border_color(inactive);
    kd_apply_frame();
}
void kd_windowed(void) {
    if(!own_window)return;ShowWindow(own_window,SW_RESTORE);
    MONITORINFO mi={sizeof mi};if(!GetMonitorInfoW(MonitorFromWindow(own_window,MONITOR_DEFAULTTONEAREST),&mi))return;
    RECT r;GetWindowRect(own_window,&r);int margin=MulDiv(16,(int)GetDpiForWindow(own_window),96);
    int width=r.right-r.left,height=r.bottom-r.top,maxw=mi.rcWork.right-mi.rcWork.left-2*margin,maxh=mi.rcWork.bottom-mi.rcWork.top-2*margin;
    if(width>maxw)width=maxw;if(height>maxh)height=maxh;if(width<1)width=1;if(height<1)height=1;
    int x=mi.rcWork.left+(mi.rcWork.right-mi.rcWork.left-width)/2,y=mi.rcWork.top+(mi.rcWork.bottom-mi.rcWork.top-height)/2;
    SetWindowPos(own_window,NULL,x,y,width,height,SWP_NOZORDER|SWP_NOACTIVATE|SWP_FRAMECHANGED);kd_apply_frame();
}
void kd_maximize(void) {if(own_window){ShowWindow(own_window,SW_MAXIMIZE);kd_apply_frame();}}
void kd_opacity(double alpha) {
    if(!own_window)return;if(alpha<.2)alpha=.2;if(alpha>1)alpha=1;
    LONG_PTR ex=GetWindowLongPtrW(own_window,GWL_EXSTYLE);
    if(alpha>=1) {if(ex&WS_EX_LAYERED)SetWindowLongPtrW(own_window,GWL_EXSTYLE,ex&~WS_EX_LAYERED);}
    else {if(!(ex&WS_EX_LAYERED))SetWindowLongPtrW(own_window,GWL_EXSTYLE,ex|WS_EX_LAYERED);SetLayeredWindowAttributes(own_window,0,(BYTE)(alpha*255),LWA_ALPHA);}
    kd_apply_frame();
}
void kd_show(int show) {
    if(!own_window)return;if(!show){ShowWindow(own_window,SW_HIDE);return;}
    POINT point;GetCursorPos(&point);MONITORINFO mi={sizeof mi};GetMonitorInfoW(MonitorFromPoint(point,MONITOR_DEFAULTTONEAREST),&mi);
    RECT r;GetWindowRect(own_window,&r);int width=r.right-r.left,height=r.bottom-r.top;
    BOOL cloak=TRUE;DwmSetWindowAttribute(own_window,13,&cloak,sizeof cloak); /* DWMWA_CLOAK until kd_reveal: no stale frame */
    SetWindowPos(own_window,HWND_TOPMOST,mi.rcWork.left+(mi.rcWork.right-mi.rcWork.left-width)/2,mi.rcWork.top+(mi.rcWork.bottom-mi.rcWork.top-height)/3,width,height,SWP_SHOWWINDOW);
    ShowWindow(own_window,SW_SHOW);kd_dummy_key();SetForegroundWindow(own_window);SetFocus(own_window);
}
void kd_reveal(void) {if(!own_window)return;BOOL cloak=FALSE;DwmSetWindowAttribute(own_window,13,&cloak,sizeof cloak);}
int kd_register(int enabled) {
    if(!own_window)return 0;int ok=RegisterHotKey(own_window,931,MOD_ALT|MOD_NOREPEAT,VK_SPACE);
    if(enabled)keyboard_hook=SetWindowsHookExW(WH_KEYBOARD_LL,kd_hook,GetModuleHandleW(NULL),0);
    NOTIFYICONDATAW n;memset(&n,0,sizeof n);n.cbSize=sizeof n;n.hWnd=own_window;n.uID=931;n.uFlags=NIF_ICON|NIF_MESSAGE|NIF_TIP;n.uCallbackMessage=WM_APP+931;n.hIcon=LoadIconW(NULL,MAKEINTRESOURCEW(32512));wcscpy(n.szTip,L"K Window Manager · Kontur");tray_on=Shell_NotifyIconW(NIM_ADD,&n);return ok;
}
int kd_event_key(void) {if(queue_read==queue_write)return 0;int key=key_queue[queue_read];last_flags=flag_queue[queue_read];queue_read=(queue_read+1)%256;return key;}
int kd_event_flags(void) {return last_flags;}
uint64_t kd_foreground(void) { return (uint64_t)(uintptr_t)GetForegroundWindow(); }
uint64_t kd_own_window(void) { return (uint64_t)(uintptr_t)own_window; }
int kd_instance(const char *name) { wchar_t *w=kd_wide(name);if(!w)return 0;instance_mutex=CreateMutexW(NULL,TRUE,w);DWORD error=GetLastError();free(w);if(error==ERROR_ALREADY_EXISTS&&instance_mutex){CloseHandle(instance_mutex);instance_mutex=NULL;}return instance_mutex!=NULL; }
void kd_hook_mode(int enabled) {hook_mode=enabled;}
typedef struct {HWND id;char *title,*exe;} KD_Window;
static KD_Window windows[1024];static int window_count;
static BOOL CALLBACK kd_enum_window(HWND h,LPARAM arg) {
    (void)arg;if(h==own_window||!IsWindowVisible(h)||GetWindowTextLengthW(h)==0||window_count==1024)return TRUE;
    LONG_PTR style=GetWindowLongPtrW(h,GWL_EXSTYLE);if(style&WS_EX_TOOLWINDOW)return TRUE;
    if(GetWindow(h,GW_OWNER)&&!(style&WS_EX_APPWINDOW))return TRUE;
    BOOL cloaked=FALSE;DwmGetWindowAttribute(h,14,&cloaked,sizeof cloaked);if(cloaked)return TRUE;
    wchar_t title[2048],exe[32768];GetWindowTextW(h,title,2048);exe[0]=0;
    DWORD pid=0;GetWindowThreadProcessId(h,&pid);HANDLE p=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
    if(p){DWORD len=32768;QueryFullProcessImageNameW(p,0,exe,&len);CloseHandle(p);}
    windows[window_count++]=(KD_Window){h,kd_utf8(title),kd_utf8(exe)};return TRUE;
}
int kd_window_count(void) {for(int i=0;i<window_count;i++){free(windows[i].title);free(windows[i].exe);}window_count=0;EnumWindows(kd_enum_window,0);return window_count;}
uint64_t kd_window_id(int i) {return i>=0&&i<window_count?(uint64_t)(uintptr_t)windows[i].id:0;}
const char *kd_window_title(int i) {return i>=0&&i<window_count&&windows[i].title?windows[i].title:"";}
const char *kd_window_exe(int i) {return i>=0&&i<window_count&&windows[i].exe?windows[i].exe:"";}
/* Foreground changes from a background process are refused (the taskbar button flashes instead).
   Our own synthetic input makes this process the last input source; the thread attachment covers the rest. */
int kd_activate(uint64_t id) {
    HWND h=(HWND)(uintptr_t)id;if(!IsWindow(h))return 0;
    HWND popup=GetLastActivePopup(h);if(popup&&IsWindowVisible(popup))h=popup;
    if(IsIconic(h))ShowWindow(h,SW_RESTORE);
    kd_dummy_key();
    if(SetForegroundWindow(h)&&GetForegroundWindow()==h)return 1;
    HWND fg=GetForegroundWindow();DWORD me=GetCurrentThreadId(),other=fg?GetWindowThreadProcessId(fg,NULL):0;
    int attached=other&&other!=me&&AttachThreadInput(me,other,TRUE);
    BringWindowToTop(h);SetForegroundWindow(h);SetActiveWindow(h);
    if(attached)AttachThreadInput(me,other,FALSE);
    return GetForegroundWindow()==h;
}
/* Primary language of the foreground keyboard layout (LANG_RUSSIAN 0x19, LANG_ENGLISH 0x09...). */
int kd_keyboard_language(void) {HWND fg=GetForegroundWindow();HKL layout=GetKeyboardLayout(fg?GetWindowThreadProcessId(fg,NULL):0);return (int)((uintptr_t)layout&0x3ff);}
int kd_instance_exists(const char *name) {wchar_t *w=kd_wide(name);if(!w)return 0;HANDLE m=OpenMutexW(SYNCHRONIZE,FALSE,w);free(w);if(m){CloseHandle(m);return 1;}return 0;}
/* Independent process (outside the kill-on-close job used by spawn): a companion that outlives us. */
int kd_start(const char *path,const char *args) {wchar_t *p=kd_wide(path),*a=kd_wide(args);INT_PTR r=p?(INT_PTR)ShellExecuteW(NULL,L"open",p,a&&*a?a:NULL,NULL,SW_SHOWNORMAL):0;free(p);free(a);return r>32;}
const char *kd_self(void) {static char *last;free(last);last=NULL;wchar_t path[32768];DWORD n=GetModuleFileNameW(NULL,path,32768);if(n&&n<32768)last=kd_utf8(path);return last?last:"";}
void kd_bind_clear(void) {binding_count=0;}
int kd_bind(int vk,int mods,int id) {if(binding_count>=256)return 0;bindings[binding_count++]=(KD_Binding){vk,mods,id};return 1;}
static int kd_rect_values[4];
int kd_rect(int i) {return i>=0&&i<4?kd_rect_values[i]:0;}
static void kd_store_rect(RECT r) {kd_rect_values[0]=r.left;kd_rect_values[1]=r.top;kd_rect_values[2]=r.right-r.left;kd_rect_values[3]=r.bottom-r.top;}
/* Work area of the monitor under the cursor (index 0) or of the primary monitor (1). */
int kd_work_area(int primary) {
    POINT p={0,0};if(!primary)GetCursorPos(&p);
    MONITORINFO mi={sizeof mi};if(!GetMonitorInfoW(MonitorFromPoint(p,primary?MONITOR_DEFAULTTOPRIMARY:MONITOR_DEFAULTTONEAREST),&mi))return 0;
    kd_store_rect(mi.rcWork);return 1;
}
int kd_window_rect(uint64_t id) {HWND h=(HWND)(uintptr_t)id;RECT r;if(!IsWindow(h))return 0;if(FAILED(DwmGetWindowAttribute(h,9,&r,sizeof r)))GetWindowRect(h,&r);kd_store_rect(r);return 1;}
/* Places the visible frame at x,y,w,h: DWM shadows are invisible borders outside it. */
int kd_place(uint64_t id,int x,int y,int w,int h) {
    HWND window=(HWND)(uintptr_t)id;if(!IsWindow(window)||w<1||h<1)return 0;
    if(IsZoomed(window)||IsIconic(window))ShowWindow(window,SW_RESTORE);
    RECT outer,frame;GetWindowRect(window,&outer);
    if(SUCCEEDED(DwmGetWindowAttribute(window,9,&frame,sizeof frame))){x-=frame.left-outer.left;y-=frame.top-outer.top;w+=(frame.left-outer.left)+(outer.right-frame.right);h+=(frame.top-outer.top)+(outer.bottom-frame.bottom);}
    return SetWindowPos(window,NULL,x,y,w,h,SWP_NOZORDER|SWP_NOACTIVATE|SWP_NOOWNERZORDER)!=0;
}
/* 0 minimize, 1 restore, 2 maximize, 3 close, 4 hide, 5 show without activation, 6 topmost, 7 not topmost. */
int kd_window_command(uint64_t id,int command) {
    HWND h=(HWND)(uintptr_t)id;if(!IsWindow(h))return 0;
    switch(command){
    case 0:return ShowWindowAsync(h,SW_MINIMIZE);
    case 1:return ShowWindowAsync(h,SW_RESTORE);
    case 2:return ShowWindowAsync(h,SW_MAXIMIZE);
    case 3:return PostMessageW(h,WM_CLOSE,0,0);
    case 4:return ShowWindowAsync(h,SW_HIDE);
    case 5:return ShowWindowAsync(h,SW_SHOWNOACTIVATE);
    case 6:return SetWindowPos(h,HWND_TOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
    case 7:return SetWindowPos(h,HWND_NOTOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
    }
    return 0;
}
/* bit 1 alive, 2 visible, 4 minimized, 8 maximized. */
int kd_window_flags(uint64_t id) {HWND h=(HWND)(uintptr_t)id;if(!IsWindow(h))return 0;return 1|(IsWindowVisible(h)?2:0)|(IsIconic(h)?4:0)|(IsZoomed(h)?8:0);}
/* Live DWM previews of other windows inside ours (Alt+Tab). Coordinates are client pixels. */
static HTHUMBNAIL thumbnails[32];static HWND thumbnail_sources[32];
void kd_thumbnails_clear(void) {for(int i=0;i<32;i++){if(thumbnails[i])DwmUnregisterThumbnail(thumbnails[i]);thumbnails[i]=NULL;thumbnail_sources[i]=NULL;}}
int kd_thumbnail(int slot,uint64_t id,int x,int y,int w,int h) {
    HWND source=(HWND)(uintptr_t)id;if(!own_window||slot<0||slot>=32||!IsWindow(source)||w<2||h<2)return 0;
    if(thumbnail_sources[slot]!=source){if(thumbnails[slot])DwmUnregisterThumbnail(thumbnails[slot]);thumbnails[slot]=NULL;thumbnail_sources[slot]=NULL;
        if(FAILED(DwmRegisterThumbnail(own_window,source,&thumbnails[slot])))return 0;thumbnail_sources[slot]=source;}
    SIZE size={0,0};DwmQueryThumbnailSourceSize(thumbnails[slot],&size);
    int dw=w,dh=h;if(size.cx>0&&size.cy>0){if((long long)size.cx*h>(long long)size.cy*w)dh=(int)((long long)w*size.cy/size.cx);else dw=(int)((long long)h*size.cx/size.cy);}
    DWM_THUMBNAIL_PROPERTIES props;memset(&props,0,sizeof props);
    props.dwFlags=DWM_TNP_RECTDESTINATION|DWM_TNP_VISIBLE|DWM_TNP_OPACITY|DWM_TNP_SOURCECLIENTAREAONLY;
    props.rcDestination=(RECT){x+(w-dw)/2,y+(h-dh)/2,x+(w-dw)/2+dw,y+(h-dh)/2+dh};props.fVisible=TRUE;props.opacity=255;props.fSourceClientAreaOnly=FALSE;
    return SUCCEEDED(DwmUpdateThumbnailProperties(thumbnails[slot],&props));
}
int kd_launch(const char *target,int app_id) {kd_refresh_environment();wchar_t *w=kd_wide(target);if(!w)return 0;wchar_t *uri=w;if(app_id){uri=calloc(wcslen(w)+24,sizeof *uri);wcscpy(uri,L"shell:AppsFolder\\");wcscat(uri,w);}INT_PTR result=(INT_PTR)ShellExecuteW(NULL,L"open",uri,NULL,NULL,SW_SHOWNORMAL);if(uri!=w)free(uri);free(w);return result>32;}
typedef struct {char *name,*id;} KD_App;
static KD_App applications[8192];static int app_count;static volatile LONG app_state;
static DWORD WINAPI kd_enum_apps(void *unused) {
    (void)unused;HRESULT hr=CoInitializeEx(NULL,COINIT_MULTITHREADED);int initialized=SUCCEEDED(hr);IShellFolder *desktop=NULL,*folder=NULL;IEnumIDList *items=NULL;PIDLIST_ABSOLUTE root=NULL;
    int success=0;
    if(FAILED(SHGetDesktopFolder(&desktop))||FAILED(SHParseDisplayName(L"shell:AppsFolder",NULL,&root,0,NULL)))goto done;
    if(FAILED(IShellFolder_BindToObject(desktop,root,NULL,&IID_IShellFolder,(void**)&folder)))goto done;
    if(FAILED(IShellFolder_EnumObjects(folder,NULL,SHCONTF_NONFOLDERS,&items)))goto done;
    LPITEMIDLIST item=NULL;
    while(app_count<8192 && IEnumIDList_Next(items,1,&item,NULL)==S_OK) {
        STRRET a,b;wchar_t name[2048],id[32768];
        if(SUCCEEDED(IShellFolder_GetDisplayNameOf(folder,item,SHGDN_NORMAL,&a))&&SUCCEEDED(StrRetToBufW(&a,item,name,2048))&&
           SUCCEEDED(IShellFolder_GetDisplayNameOf(folder,item,SHGDN_FORPARSING,&b))&&SUCCEEDED(StrRetToBufW(&b,item,id,32768))) {
            wchar_t *last=wcsrchr(id,L'\\');applications[app_count++]=(KD_App){kd_utf8(name),kd_utf8(last?last+1:id)};
        }
        CoTaskMemFree(item);item=NULL;
    }
    success=1;
done:
    if(items)IEnumIDList_Release(items);if(folder)IShellFolder_Release(folder);if(desktop)IShellFolder_Release(desktop);CoTaskMemFree(root);if(initialized)CoUninitialize();InterlockedExchange(&app_state,success?2:-1);return 0;
}
int kd_apps_start(void) {if(InterlockedCompareExchange(&app_state,1,1)==1)return 0;for(int i=0;i<app_count;i++){free(applications[i].name);free(applications[i].id);}app_count=0;InterlockedExchange(&app_state,1);HANDLE thread=CreateThread(NULL,0,kd_enum_apps,NULL,0,NULL);if(!thread){InterlockedExchange(&app_state,-1);return 0;}CloseHandle(thread);return 1;}
int kd_apps_state(void){return (int)InterlockedCompareExchange(&app_state,0,0);}
int kd_apps_count(void){return app_state==2?app_count:0;}
const char *kd_apps_name(int i){return i>=0&&i<app_count&&applications[i].name?applications[i].name:"";}
const char *kd_apps_id(int i){return i>=0&&i<app_count&&applications[i].id?applications[i].id:"";}
const char *kd_start_menu(int common) {static char path[32768];wchar_t w[32768];if(SUCCEEDED(SHGetFolderPathW(NULL,common?CSIDL_COMMON_STARTMENU:CSIDL_STARTMENU,NULL,0,w))){char *s=kd_utf8(w);if(s){snprintf(path,sizeof path,"%s",s);free(s);return path;}}return "";}
static HANDLE watchers[2]={INVALID_HANDLE_VALUE,INVALID_HANDLE_VALUE};
void kd_watch(const char *first,const char *second) {
    const char *paths[2]={first,second};for(int i=0;i<2;i++){if(watchers[i]!=INVALID_HANDLE_VALUE)FindCloseChangeNotification(watchers[i]);wchar_t *w=kd_wide(paths[i]);if(!w){watchers[i]=INVALID_HANDLE_VALUE;continue;}wchar_t *slash=wcsrchr(w,L'\\');if(slash)*slash=0;watchers[i]=FindFirstChangeNotificationW(w,TRUE,FILE_NOTIFY_CHANGE_FILE_NAME|FILE_NOTIFY_CHANGE_DIR_NAME|FILE_NOTIFY_CHANGE_LAST_WRITE);free(w);}
}
int kd_watch_changed(void) {int changed=0;for(int i=0;i<2;i++){if(watchers[i]!=INVALID_HANDLE_VALUE&&WaitForSingleObject(watchers[i],0)==WAIT_OBJECT_0){changed=1;if(!FindNextChangeNotification(watchers[i])){FindCloseChangeNotification(watchers[i]);watchers[i]=INVALID_HANDLE_VALUE;}}}return changed;}
int kd_confirm(const char *title,const char *message){wchar_t *t=kd_wide(title),*m=kd_wide(message);int r=MessageBoxW(own_window,m?m:L"",t?t:L"Kontur",MB_YESNOCANCEL|MB_ICONQUESTION);free(t);free(m);return r==IDYES?1:r==IDNO?0:-1;}
const char *kd_pick(int folder,int save) {
    static char result[32768];result[0]=0;wchar_t file[32768]=L"";
    if(folder){BROWSEINFOW info;memset(&info,0,sizeof info);info.hwndOwner=own_window;info.ulFlags=BIF_RETURNONLYFSDIRS|BIF_NEWDIALOGSTYLE;HRESULT apartment=CoInitializeEx(NULL,COINIT_APARTMENTTHREADED);LPITEMIDLIST p=SHBrowseForFolderW(&info);if(p){SHGetPathFromIDListW(p,file);CoTaskMemFree(p);}if(SUCCEEDED(apartment))CoUninitialize();}
    else {OPENFILENAMEW o;memset(&o,0,sizeof o);o.lStructSize=sizeof o;o.hwndOwner=own_window;o.lpstrFile=file;o.nMaxFile=32768;o.Flags=OFN_EXPLORER|OFN_NOCHANGEDIR|(save?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);if(save)GetSaveFileNameW(&o);else GetOpenFileNameW(&o);}
    char *s=kd_utf8(file);if(s){snprintf(result,sizeof result,"%s",s);free(s);}return result;
}
void kd_detach(void){
    kd_backdrop_blur(0);
    kd_thumbnails_clear();binding_count=0;
    UnregisterHotKey(own_window,931);
    if(keyboard_hook)UnhookWindowsHookEx(keyboard_hook);
    if(tray_on){NOTIFYICONDATAW n;memset(&n,0,sizeof n);n.cbSize=sizeof n;n.hWnd=own_window;n.uID=931;Shell_NotifyIconW(NIM_DELETE,&n);}
    frame_enabled=0;
    kd_corner_region(0);
    fallback_radius=region_width=region_height=region_diameter=0;
    if(own_window&&original_proc)SetWindowLongPtrW(own_window,GWLP_WNDPROC,(LONG_PTR)original_proc);
    own_window=NULL;original_proc=NULL;borderless_window=0;
    for(int i=1;i<128;i++)kd_close(i);
    if(instance_mutex){CloseHandle(instance_mutex);instance_mutex=NULL;}
}
const char *kd_absolute(const char *path){static char *last;free(last);last=NULL;wchar_t *w=kd_wide(path);wchar_t out[32768];if(w&&GetFullPathNameW(w,32768,out,NULL))last=kd_utf8(out);free(w);return last?last:"";}
const char *kd_canonical(const char *path) {
    static char *last;
    free(last);
    last = NULL;
    wchar_t *wide = kd_wide(path);
    if (!wide) return NULL;
    HANDLE file = CreateFileW(wide, 0,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
        OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    free(wide);
    if (file == INVALID_HANDLE_VALUE) return NULL;
    wchar_t out[32768];
    DWORD length = GetFinalPathNameByHandleW(file, out, 32768, FILE_NAME_NORMALIZED);
    CloseHandle(file);
    if (!length || length >= 32768) return NULL;
    wchar_t *name = out;
    if (wcsncmp(out, L"\\\\?\\UNC\\", 8) == 0) {
        out[6] = L'\\';
        name = out + 6;
    } else if (wcsncmp(out, L"\\\\?\\", 4) == 0) {
        name = out + 4;
    }
    last = kd_utf8(name);
    return last;
}
int kd_trash(const char *path){wchar_t *w=kd_wide(path);if(!w)return 0;size_t n=wcslen(w);wchar_t *multi=calloc(n+2,sizeof *multi);memcpy(multi,w,n*sizeof *w);free(w);SHFILEOPSTRUCTW op;memset(&op,0,sizeof op);op.hwnd=own_window;op.wFunc=FO_DELETE;op.pFrom=multi;op.fFlags=FOF_ALLOWUNDO|FOF_NOCONFIRMATION|FOF_NOERRORUI;int code=SHFileOperationW(&op);free(multi);return code==0&&!op.fAnyOperationsAborted;}
const char *kd_font(const char *family){static char *last;free(last);last=NULL;wchar_t *name=kd_wide(family);if(!name)return "";wchar_t *end=wcschr(name,L',');if(end)*end=0;HKEY key;const wchar_t *roots[]={L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Fonts"};
    for(int scope=0;scope<2&&!last;scope++){if(RegOpenKeyExW(scope?HKEY_LOCAL_MACHINE:HKEY_CURRENT_USER,roots[0],0,KEY_READ,&key)!=ERROR_SUCCESS)continue;for(DWORD i=0;;i++){wchar_t value[512],file[32768];DWORD vn=512,fn=sizeof file,type=0;if(RegEnumValueW(key,i,value,&vn,NULL,&type,(BYTE*)file,&fn)!=ERROR_SUCCESS)break;if(type==REG_SZ&&StrStrIW(value,name)){wchar_t path[32768];if(PathIsRelativeW(file)){GetWindowsDirectoryW(path,32768);wcscat(path,L"\\Fonts\\");wcscat(path,file);}else wcscpy(path,file);last=kd_utf8(path);break;}}RegCloseKey(key);}free(name);return last?last:"";}

/* Image on the clipboard as PNG bytes: the registered "PNG" format as is, otherwise
   CF_DIB (screenshots, browsers) converted to RGBA and encoded with stb_image_write. */
#define STB_IMAGE_WRITE_STATIC
#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STBI_WRITE_NO_STDIO
#include "../../../vendor/stb/stb_image_write.h"
static void kd_image_append(void *context, void *data, int size) {
    (void)context;
    if (size <= 0 || kd_image_bytes < 0) return;
    unsigned char *grown = realloc(kd_image, (size_t)kd_image_bytes + (size_t)size);
    if (!grown) { kd_image_bytes = -1; return; }
    kd_image = grown;
    memcpy(kd_image + kd_image_bytes, data, (size_t)size);
    kd_image_bytes += size;
}
static int kd_image_from_dib(const unsigned char *data, SIZE_T size) {
    if (size < sizeof(BITMAPINFOHEADER)) return 0;
    BITMAPINFOHEADER header;
    memcpy(&header, data, sizeof header);
    if (header.biSize < sizeof header || header.biHeight < -16384) return 0;
    int width = header.biWidth, height = header.biHeight < 0 ? -header.biHeight : header.biHeight;
    int bits = header.biBitCount;
    if (width <= 0 || height <= 0 || width > 16384 || height > 16384 || (bits != 24 && bits != 32)) return 0;
    if (header.biCompression != BI_RGB && header.biCompression != BI_BITFIELDS) return 0;
    size_t offset = header.biSize + (size_t)header.biClrUsed * 4;
    if (header.biCompression == BI_BITFIELDS && header.biSize == sizeof(BITMAPINFOHEADER)) offset += 12;
    size_t stride = ((size_t)width * (size_t)bits + 31) / 32 * 4;
    if (offset > size || stride * (size_t)height > size - offset) return 0;
    /* PNG row filters may read the preceding scanline. Initialize the entire
       tightly packed buffer independently of the clipboard's row padding. */
    unsigned char *rgba = calloc((size_t)width * (size_t)height, 4);
    if (!rgba) return 0;
    int opaque = 1;
    for (int y = 0; y < height && bits == 32; y++)
        for (int x = 0; x < width; x++)
            if (data[offset + (size_t)y * stride + (size_t)x * 4 + 3]) opaque = 0;
    for (int y = 0; y < height; y++) {
        const unsigned char *row = data + offset + (size_t)(header.biHeight < 0 ? y : height - 1 - y) * stride;
        unsigned char *out = rgba + (size_t)y * (size_t)width * 4;
        for (int x = 0; x < width; x++) {
            const unsigned char *px = row + (size_t)x * (size_t)(bits / 8);
            out[x * 4] = px[2];
            out[x * 4 + 1] = px[1];
            out[x * 4 + 2] = px[0];
            out[x * 4 + 3] = bits == 32 && !opaque ? px[3] : 255;
        }
    }
    int done = stbi_write_png_to_func(kd_image_append, NULL, width, height, 4, rgba, width * 4);
    free(rgba);
    return done && kd_image_bytes > 0;
}
const unsigned char *kd_clipboard_image(void) {
    free(kd_image);
    kd_image = NULL;
    kd_image_bytes = 0;
    if (!OpenClipboard(own_window)) { kd_fail("clipboard is busy"); return NULL; }
    UINT png = RegisterClipboardFormatW(L"PNG");
    HANDLE handle = png && IsClipboardFormatAvailable(png) ? GetClipboardData(png) : NULL;
    int dib = 0;
    if (!handle && IsClipboardFormatAvailable(CF_DIB)) { handle = GetClipboardData(CF_DIB); dib = 1; }
    const unsigned char *data = handle ? GlobalLock(handle) : NULL;
    SIZE_T size = data ? GlobalSize(handle) : 0;
    if (data && size > 0 && size <= (SIZE_T)64 * 1024 * 1024) {
        if (dib) {
            if (!kd_image_from_dib(data, size)) { free(kd_image); kd_image = NULL; kd_image_bytes = 0; }
        } else if ((kd_image = malloc(size))) {
            memcpy(kd_image, data, size);
            kd_image_bytes = (int)size;
        }
    }
    if (data) GlobalUnlock(handle);
    CloseClipboard();
    if (kd_image_bytes <= 0) { free(kd_image); kd_image = NULL; kd_image_bytes = 0; }
    return kd_image;
}
#else
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/wait.h>
#include <sys/ioctl.h>
#include <pty.h>
typedef struct {pid_t pid;int input,output,errors,pty,done,status;} KD_Process;
static KD_Process processes[128];
int kd_spawn(const char *args,int length,const char *cwd,int terminal,int cols,int rows) {
    signal(SIGPIPE,SIG_IGN);
    int id;for(id=1;id<128&&processes[id].pid;id++) {}if(id==128){kd_fail("Too many child processes");return 0;}
    char *copy=malloc((size_t)length+1);if(!copy)return 0;memcpy(copy,args,(size_t)length);copy[length]=0;char *argv[256];int count=0;
    for(int i=0;i<length&&count<255;){argv[count++]=copy+i;size_t n=strnlen(copy+i,(size_t)(length-i));if(n==(size_t)(length-i)){free(copy);return 0;}i+=(int)n+1;}argv[count]=NULL;
    if(!count){free(copy);return 0;}int in[2]={-1,-1},out[2]={-1,-1},err[2]={-1,-1},master=-1;pid_t pid=-1;
    if(terminal){struct winsize size;memset(&size,0,sizeof size);size.ws_col=(unsigned short)cols;size.ws_row=(unsigned short)rows;pid=forkpty(&master,NULL,NULL,&size);}
    else {
        if(pipe(in)||pipe(out)||pipe(err)){for(int i=0;i<2;i++){if(in[i]>=0)close(in[i]);if(out[i]>=0)close(out[i]);if(err[i]>=0)close(err[i]);}free(copy);return 0;}
        for(int i=0;i<2;i++){fcntl(in[i],F_SETFD,FD_CLOEXEC);fcntl(out[i],F_SETFD,FD_CLOEXEC);fcntl(err[i],F_SETFD,FD_CLOEXEC);}
        pid=fork();
    }
    if (pid == 0) {
        if (!terminal) {
            setsid();
            dup2(in[0], STDIN_FILENO);
            dup2(out[1], STDOUT_FILENO);
            dup2(err[1], STDERR_FILENO);
            for (int i = 0; i < 2; i++) {
                close(in[i]);
                close(out[i]);
                close(err[i]);
            }
        }
        if (cwd && *cwd && chdir(cwd) != 0) {
            static const char message[] = "Cannot open process working directory\n";
            (void)write(STDERR_FILENO, message, sizeof message - 1);
            _exit(126);
        }
        if (terminal) setenv("TERM", "xterm-256color", 1);
        execvp(argv[0], argv);
        _exit(127);
    }
    free(copy);if(pid<0){if(master>=0)close(master);for(int i=0;i<2;i++){if(in[i]>=0)close(in[i]);if(out[i]>=0)close(out[i]);if(err[i]>=0)close(err[i]);}kd_fail(strerror(errno));return 0;}
    KD_Process *p=&processes[id];*p=(KD_Process){.pid=pid,.input=terminal?master:in[1],.output=terminal?master:out[0],.errors=terminal?-1:err[0],.pty=terminal};
    if(!terminal){close(in[0]);close(out[1]);close(err[1]);}
    fcntl(p->output,F_SETFD,FD_CLOEXEC);fcntl(p->input,F_SETFD,FD_CLOEXEC);
    fcntl(p->output,F_SETFL,fcntl(p->output,F_GETFL)|O_NONBLOCK);if(p->errors>=0)fcntl(p->errors,F_SETFL,fcntl(p->errors,F_GETFL)|O_NONBLOCK);return id;
}
const char *kd_read(int id,int stream){kd_bytes=0;kd_buffer[0]=0;if(id<1||id>=128||!processes[id].pid)return kd_buffer;int fd=stream?processes[id].errors:processes[id].output;if(fd>=0){ssize_t n=read(fd,kd_buffer,262144);if(n>0){kd_bytes=(int)n;kd_buffer[n]=0;}}return kd_buffer;}
int kd_write(int id,const char *data,int size){if(id<1||id>=128||!processes[id].pid||size<0)return -1;ssize_t n=write(processes[id].input,data,(size_t)size);return n<0?-1:(int)n;}
int kd_resize(int id,int cols,int rows){if(id<1||id>=128||!processes[id].pty)return 0;struct winsize size;memset(&size,0,sizeof size);size.ws_col=(unsigned short)cols;size.ws_row=(unsigned short)rows;return ioctl(processes[id].output,TIOCSWINSZ,&size)==0;}
int kd_status(int id) {
    if (id < 1 || id >= 128 || !processes[id].pid) return -2;
    KD_Process *p = &processes[id];
    if (!p->done) {
        int status;
        pid_t result;
        do { result = waitpid(p->pid, &status, WNOHANG); } while (result < 0 && errno == EINTR);
        if (result == 0) return -1;
        p->done = 1;
        p->status = result < 0 ? -2 : WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    }
    return p->status;
}
void kd_close(int id){if(id<1||id>=128||!processes[id].pid)return;KD_Process *p=&processes[id];if(!p->done){kill(-p->pid,SIGKILL);kill(p->pid,SIGKILL);waitpid(p->pid,NULL,0);}close(p->input);if(p->output!=p->input)close(p->output);if(p->errors>=0)close(p->errors);memset(p,0,sizeof *p);}
void kd_attach(void*w,void*d,int p){(void)w;(void)d;(void)p;signal(SIGPIPE,SIG_IGN);}
void kd_detach(void){for(int i=1;i<128;i++)kd_close(i);}
void kd_frame(int r,uint32_t a,uint32_t b,int radius){(void)r;(void)a;(void)b;(void)radius;}void kd_windowed(void){}void kd_maximize(void){}
void kd_show(int n){(void)n;}void kd_opacity(double n){(void)n;}void kd_borderless(int n){(void)n;}
int kd_backdrop_blur(int enabled){(void)enabled;return 0;}
int kd_register(int n){(void)n;return 0;}int kd_event_key(void){return 0;}int kd_event_flags(void){return 0;}void kd_hook_mode(int n){(void)n;}
uint64_t kd_foreground(void){return 0;}uint64_t kd_own_window(void){return 0;}int kd_instance(const char*n){(void)n;return 1;}
int kd_window_count(void){return 0;}uint64_t kd_window_id(int i){(void)i;return 0;}const char*kd_window_title(int i){(void)i;return "";}const char*kd_window_exe(int i){(void)i;return "";}int kd_activate(uint64_t i){(void)i;return 0;}
int kd_launch(const char*t,int a){(void)a;pid_t p=fork();if(p==0){execlp("xdg-open","xdg-open",t,(char*)NULL);_exit(127);}return p>0;}
int kd_apps_start(void){return 0;}int kd_apps_state(void){return -1;}int kd_apps_count(void){return 0;}const char*kd_apps_name(int i){(void)i;return "";}const char*kd_apps_id(int i){(void)i;return "";}const char*kd_start_menu(int c){(void)c;return "";}
void kd_watch(const char*a,const char*b){(void)a;(void)b;}int kd_watch_changed(void){return 0;}
int kd_confirm(const char*t,const char*m){(void)t;(void)m;return -1;}const char*kd_pick(int f,int s){(void)f;(void)s;return "";}
const char *kd_absolute(const char *path){static char out[32768];char *real=realpath(path,NULL);if(real){snprintf(out,sizeof out,"%s",real);free(real);}else if(path[0]=='/'){snprintf(out,sizeof out,"%s",path);}else{if(!getcwd(out,sizeof out))return "";size_t n=strlen(out);snprintf(out+n,sizeof out-n,"/%s",path);}return out;}
const char *kd_canonical(const char *path) {
    static char *last;
    free(last);
    last = realpath(path, NULL);
    return last;
}
int kd_trash(const char *path){(void)path;return 0;}
const char *kd_font(const char *family){(void)family;return "";}
const unsigned char *kd_clipboard_image(void){free(kd_image);kd_image=NULL;kd_image_bytes=0;return NULL;}
int kd_keyboard_language(void){return 0;}int kd_instance_exists(const char*n){(void)n;return 0;}
int kd_start(const char*p,const char*a){pid_t c=fork();if(c==0){setsid();if(a&&*a)execl(p,p,a,(char*)NULL);else execl(p,p,(char*)NULL);_exit(127);}return c>0;}
const char*kd_self(void){static char out[4096];ssize_t n=readlink("/proc/self/exe",out,sizeof out-1);out[n>0?n:0]=0;return out;}
void kd_reveal(void){}void kd_bind_clear(void){}int kd_bind(int v,int m,int i){(void)v;(void)m;(void)i;return 0;}int kd_rect(int i){(void)i;return 0;}
int kd_work_area(int p){(void)p;return 0;}int kd_window_rect(uint64_t i){(void)i;return 0;}int kd_place(uint64_t i,int x,int y,int w,int h){(void)i;(void)x;(void)y;(void)w;(void)h;return 0;}
int kd_window_command(uint64_t i,int c){(void)i;(void)c;return 0;}int kd_window_flags(uint64_t i){(void)i;return 0;}
void kd_thumbnails_clear(void){}int kd_thumbnail(int s,uint64_t i,int x,int y,int w,int h){(void)s;(void)i;(void)x;(void)y;(void)w;(void)h;return 0;}
#endif
