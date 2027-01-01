#include "native.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

void ktf_free(void *data) {
    free(data);
}
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
EM_JS(uint32_t,ktf_js_start,(const char *path,const char *headers,int image,int encoded_limit,int decoded_limit,int timeout_ms),{
    let state=Module.konturTransfers;
    if(!state)state=Module.konturTransfers={next:1,jobs:new Map()};
    if(state.jobs.size>=64||state.next>2147483647)return 0;
    const id=state.next++,name=UTF8ToString(path),raw=UTF8ToString(headers);
    const job={id,status:1,received:0,total:0,size:0,width:0,height:0,error:"",taken:false};
    state.jobs.set(id,job);
    const alive=()=>state.jobs.get(id)===job&&job.status===1;
    const cleanup=()=>{clearTimeout(job.timer);if(job.worker){job.worker.terminate();job.worker=null;}if(job.objectURL){URL.revokeObjectURL(job.objectURL);job.objectURL="";}};
    job.cancel=()=>{if(alive()){job.status=4;job.error='transfer canceled';cleanup();}};
    job.fail=error=>{if(alive()){job.status=3;job.error=error?.message||String(error);cleanup();}};
    try{
        function background(){
            self.onmessage=async event=>{
                const x=event.data;
                const controller=new AbortController();
                let timer=setTimeout(()=>controller.abort(),x.timeout);
                try{
                    let data=x.bytes,total=0,mime="";
                    if(!data){
                        const headers=new Headers();
                        for(const line of x.headers.split(String.fromCharCode(13,10))){if(!line)continue;const colon=line.indexOf(':');if(colon<1)throw Error('invalid HTTP header');headers.append(line.slice(0,colon),line.slice(colon+1).trim());}
                        const response=await fetch(x.url,{headers,credentials:'same-origin',signal:controller.signal});
                        if(!response.ok)throw Error('HTTP '+response.status);
                        const content=response.headers.get('content-length');
                        total=content&&/^[0-9]+$/.test(content)?Number(content):0;
                        if(!Number.isSafeInteger(total)||total>x.encoded)throw Error('encoded resource exceeds byte limit');
                        mime=response.headers.get('content-type')||"";
                        const chunks=[];let length=0,lastProgress=0;
                        if(response.body){
                            const reader=response.body.getReader();
                            for(;;){const part=await reader.read();if(part.done)break;length+=part.value.byteLength;if(length>x.encoded){controller.abort();throw Error('encoded resource exceeds byte limit');}chunks.push(part.value);const now=Date.now();if(now-lastProgress>=16){self.postMessage({progress:length,total});lastProgress=now;}}
                        }else{
                            const part=new Uint8Array(await response.arrayBuffer());length=part.byteLength;if(length>x.encoded)throw Error('encoded resource exceeds byte limit');chunks.push(part);
                        }
                        data=new Uint8Array(length);let at=0;for(const part of chunks){data.set(part,at);at+=part.length;}
                    }else data=new Uint8Array(data);
                    if(data.byteLength>x.encoded)throw Error('encoded resource exceeds byte limit');
                    self.postMessage({progress:data.byteLength,total:total||data.byteLength});
                    let width=0,height=0;
                    const parts=[];
                    if(x.image){
                        if(typeof createImageBitmap!=='function'||typeof OffscreenCanvas!=='function')throw Error('background image decoding requires createImageBitmap and OffscreenCanvas');
                        const bitmap=await createImageBitmap(new Blob([data],{type:mime}),{premultiplyAlpha:'none',colorSpaceConversion:'none'});
                        try{
                            width=bitmap.width;height=bitmap.height;
                            const bytes=width*height*4;
                            if(width<1||height<1||width>16384||height>16384||!Number.isSafeInteger(bytes)||bytes>x.decoded)throw Error('decoded image exceeds byte or dimension limit');
                            // Scale in the browser worker, using the platform's premultiplied
                            // image filter. Transfer each buffer once, without concatenation.
                            let source=bitmap,w=width,h=height,remaining=x.decoded;
                            for(;;){
                                remaining-=w*h*4;
                                if(remaining<0)throw Error('mip chain exceeds decoded limit');
                                const canvas=new OffscreenCanvas(w,h),ctx=canvas.getContext('2d',{alpha:true,willReadFrequently:true});
                                if(!ctx)throw Error('background 2D image decoder unavailable');
                                ctx.globalCompositeOperation='copy';
                                ctx.drawImage(source,0,0,w,h);
                                if(source===bitmap)bitmap.close();
                                else source.width=0;
                                parts.push(ctx.getImageData(0,0,w,h).data.buffer);
                                if(x.image!==2||(w===1&&h===1))break;
                                source=canvas;w=Math.max(1,w>>1);h=Math.max(1,h>>1);
                            }
                        }finally{bitmap.close();}
                    }else parts.push(data.buffer);
                    clearTimeout(timer);timer=0;
                    self.postMessage({done:true,width,height,parts},parts);
                }catch(error){controller.abort();self.postMessage({error:error?.name==='AbortError'?'transfer timed out':error?.message||String(error)});}
                finally{if(timer)clearTimeout(timer);}
            };
        }
        const source='('+background.toString()+')();';
        job.objectURL=URL.createObjectURL(new Blob([source],{type:'text/javascript'}));
        job.worker=new Worker(job.objectURL);
        job.worker.onerror=event=>job.fail(event.message||'resource worker failed');
        job.worker.onmessage=event=>{
            if(!alive())return;
            const value=event.data;
            if(value.error){job.fail(value.error);return;}
            if(value.progress!==undefined){job.received=value.progress;job.total=value.total;}
            if(value.done){
                job.data=value.parts;job.size=0;
                for(const part of job.data)job.size+=part.byteLength;
                job.width=value.width;job.height=value.height;job.status=2;cleanup();
            }
        };
        job.timer=setTimeout(()=>job.fail('transfer timed out'),timeout_ms);
        let bytes=null;
        const remote=name.toLowerCase().startsWith('http://')||name.toLowerCase().startsWith('https://');
        if(!remote&&typeof FS!=='undefined'){
            const candidates=[name,'/'+name,'assets/'+name,'/assets/'+name];
            for(const candidate of candidates){
                let stat;try{stat=FS.stat(candidate);}catch(_){continue;}
                if(!FS.isFile(stat.mode))continue;
                if(stat.size>encoded_limit)throw Error('encoded resource exceeds byte limit');
                const file=FS.readFile(candidate);bytes=file.byteOffset===0&&file.byteLength===file.buffer.byteLength?file.buffer:file.buffer.slice(file.byteOffset,file.byteOffset+file.byteLength);break;
            }
        }
        const logical=!remote&&!name.startsWith('/')&&!name.startsWith('./')&&!name.startsWith('../')&&!name.startsWith('assets/')?'assets/'+name:name;
        const url=new URL(logical,typeof document!=='undefined'?document.baseURI:globalThis.location.href).href;
        job.worker.postMessage({url,headers:raw,image,encoded:encoded_limit,decoded:decoded_limit,timeout:timeout_ms,bytes},bytes?[bytes]:[]);
    }catch(error){job.fail(error);}
    return id;
});
EM_JS(int,ktf_js_status,(uint32_t id),{ return Module.konturTransfers ?.jobs.get(id) ?.status || 0;});
EM_JS(double,ktf_js_value,(uint32_t id,int field),{
    const j=Module.konturTransfers?.jobs.get(id);if(!j)return 0;
    return field===0?j.received:field===1?j.total:field===2?j.size:field===3?j.width:j.height;
});

uint64_t ktf_received(uint32_t id) {
    return (uint64_t)ktf_js_value(id, 0);
}

uint64_t ktf_total(uint32_t id) {
    return (uint64_t)ktf_js_value(id, 1);
}

uint64_t ktf_size(uint32_t id) {
    return (uint64_t)ktf_js_value(id, 2);
}

int ktf_width(uint32_t id) {
    return (int)ktf_js_value(id, 3);
}

int ktf_height(uint32_t id) {
    return (int)ktf_js_value(id, 4);
}

EM_JS(int,ktf_js_error,(uint32_t id,char *buffer,int capacity),{
    const j=Module.konturTransfers?.jobs.get(id),message=j?(j.error||(j.status===2?(j.taken?'payload already taken':""):'resource is not ready')):'stale or invalid transfer';
    if(capacity<=0)return 0;stringToUTF8(message,buffer,capacity);let n=0;while(n<capacity-1&&HEAPU8[buffer+n])n++;return n;
});
EM_JS(unsigned char *,ktf_js_read,(uint32_t id,int offset,int count,int take),{
    const j=Module.konturTransfers?.jobs.get(id);if(!j||j.status!==2||j.taken)return 0;
    const length=take?j.size:count;
    if(offset<0||length<0||offset+length>j.size)return 0;
    const p=_malloc(Math.max(1,length));if(!p)return 0;
    let start=offset,written=0;
    for(const part of j.data){
        if(written===length)break;
        if(start>=part.byteLength){start-=part.byteLength;continue;}
        const n=Math.min(length-written,part.byteLength-start);
        HEAPU8.set(new Uint8Array(part,start,n),p+written);
        written+=n;start=0;
    }
    if(take){j.taken=true;j.data=null;}
    return p;
});
EM_JS(void,ktf_js_cancel,(uint32_t id),{ Module.konturTransfers ?.jobs.get(id) ?.cancel();});
EM_JS(void,ktf_js_close,(uint32_t id),{const state=Module.konturTransfers,j=state?.jobs.get(id);if(j){j.cancel();j.data=null;state.jobs.delete(id);}});

void ktf_execute(uint32_t id) {
    (void)id;
}

uint32_t ktf_start(const char *p, const char *h, int i, int e, int d, int t) {
    return ktf_js_start(p, h, i, e, d, t);
}

int ktf_status(uint32_t id) {
    return ktf_js_status(id);
}

int ktf_error(uint32_t id, char *p, int n) {
    return ktf_js_error(id, p, n);
}

unsigned char *ktf_take(uint32_t id) {
    return ktf_js_read(id, 0, 0, 1);
}

unsigned char *ktf_read_window(uint32_t id, int offset, int count) {
    return ktf_js_read(id, offset, count, 0);
}

void ktf_cancel(uint32_t id) {
    ktf_js_cancel(id);
}

void ktf_close(uint32_t id) {
    ktf_js_close(id);
}
#elif defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <wchar.h>

typedef struct {
    uint32_t id;
    LONG references, canceled;
    int status, executing, timeout;
    uint64_t received, total, size;
    unsigned char *data;
    wchar_t *url, *headers;
    int limit;
    char error[512];
} ktf_job;

static INIT_ONCE ktf_once = INIT_ONCE_STATIC_INIT;
static CRITICAL_SECTION ktf_lock;
static ktf_job *ktf_jobs[64];
static uint32_t ktf_sequence;

typedef struct {
    BOOL(WINAPI *crack)
    (LPCWSTR, DWORD, DWORD, LPURL_COMPONENTS);
    HINTERNET(WINAPI *open)
    (LPCWSTR, DWORD, LPCWSTR, LPCWSTR, DWORD);
    BOOL(WINAPI *set)
    (HINTERNET, DWORD, LPVOID, DWORD);
    BOOL(WINAPI *timeouts)
    (HINTERNET, int, int, int, int);
    HINTERNET(WINAPI *connect)
    (HINTERNET, LPCWSTR, INTERNET_PORT, DWORD);
    HINTERNET(WINAPI *request)
    (HINTERNET, LPCWSTR, LPCWSTR, LPCWSTR, LPCWSTR, LPCWSTR *, DWORD);
    BOOL(WINAPI *send)
    (HINTERNET, LPCWSTR, DWORD, LPVOID, DWORD, DWORD, DWORD_PTR);
    BOOL(WINAPI *receive)
    (HINTERNET, LPVOID);
    BOOL(WINAPI *headers)
    (HINTERNET, DWORD, LPCWSTR, LPVOID, LPDWORD, LPDWORD);
    BOOL(WINAPI *read)
    (HINTERNET, LPVOID, DWORD, LPDWORD);
    BOOL(WINAPI *close)
    (HINTERNET);
    HMODULE module;
    int ready;
} ktf_winhttp;

static ktf_winhttp ktf_win;

static BOOL CALLBACK ktf_init(PINIT_ONCE once, PVOID p, PVOID *ctx) {
    (void)once;
    (void)p;
    (void)ctx;
    InitializeCriticalSection(&ktf_lock);
    HMODULE module = LoadLibraryExW(L"winhttp.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) {
        wchar_t path[32768];
        UINT n = GetSystemDirectoryW(path, 32755);
        if (n && n < 32755) {
            wcscat(path, L"\\winhttp.dll");
            module = LoadLibraryW(path);
        }
    }
    if (!module)
        return TRUE;
    ktf_win.module = module;
#define KTF_LOAD(field, name)                                   \
    do {                                                        \
        FARPROC address = GetProcAddress(module, name);         \
        if (!address)                                           \
            return TRUE;                                        \
        memcpy(&ktf_win.field, &address, sizeof ktf_win.field); \
    } while (0)
    KTF_LOAD(crack, "WinHttpCrackUrl");
    KTF_LOAD(open, "WinHttpOpen");
    KTF_LOAD(set, "WinHttpSetOption");
    KTF_LOAD(timeouts, "WinHttpSetTimeouts");
    KTF_LOAD(connect, "WinHttpConnect");
    KTF_LOAD(request, "WinHttpOpenRequest");
    KTF_LOAD(send, "WinHttpSendRequest");
    KTF_LOAD(receive, "WinHttpReceiveResponse");
    KTF_LOAD(headers, "WinHttpQueryHeaders");
    KTF_LOAD(read, "WinHttpReadData");
    KTF_LOAD(close, "WinHttpCloseHandle");
#undef KTF_LOAD
    ktf_win.ready = 1;
    return TRUE;
}

#define WinHttpCrackUrl ktf_win.crack
#define WinHttpOpen ktf_win.open
#define WinHttpSetOption ktf_win.set
#define WinHttpSetTimeouts ktf_win.timeouts
#define WinHttpConnect ktf_win.connect
#define WinHttpOpenRequest ktf_win.request
#define WinHttpSendRequest ktf_win.send
#define WinHttpReceiveResponse ktf_win.receive
#define WinHttpQueryHeaders ktf_win.headers
#define WinHttpReadData ktf_win.read
#define WinHttpCloseHandle ktf_win.close

static void ktf_enter(void) {
    InitOnceExecuteOnce(&ktf_once, ktf_init, NULL, NULL);
    EnterCriticalSection(&ktf_lock);
}

static ktf_job *ktf_find(uint32_t id) {
    for (int i = 0; i < 64; i++)
        if (ktf_jobs[i] && ktf_jobs[i]->id == id)
            return ktf_jobs[i];
    return NULL;
}

static ktf_job *ktf_acquire(uint32_t id) {
    ktf_enter();
    ktf_job *j = ktf_find(id);
    if (j)
        InterlockedIncrement(&j->references);
    LeaveCriticalSection(&ktf_lock);
    return j;
}

static void ktf_release_job(ktf_job *j) {
    if (j && InterlockedDecrement(&j->references) == 0) {
        free(j->data);
        free(j->url);
        free(j->headers);
        free(j);
    }
}

static wchar_t *ktf_wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    if (n < 1)
        return NULL;
    wchar_t *w = malloc((size_t)n * sizeof *w);
    if (w && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, n)) {
        free(w);
        return NULL;
    }
    return w;
}

uint32_t ktf_start(const char *path, const char *headers, int image, int encoded_limit, int decoded_limit, int timeout_ms) {
    (void)image;
    (void)decoded_limit;
    if (!path || !headers || encoded_limit < 1 || encoded_limit > 268435456 || timeout_ms < 1 || timeout_ms > 600000)
        return 0;
    ktf_job *j = calloc(1, sizeof *j);
    if (!j)
        return 0;
    j->url = ktf_wide(path);
    j->headers = ktf_wide(headers);
    j->references = 1;
    j->status = 1;
    j->limit = encoded_limit;
    j->timeout = timeout_ms;
    if (!j->url || !j->headers) {
        ktf_release_job(j);
        return 0;
    }
    ktf_enter();
    if (!ktf_win.ready) {
        LeaveCriticalSection(&ktf_lock);
        ktf_release_job(j);
        return 0;
    }
    int at = 0;
    while (at < 64 && ktf_jobs[at])
        at++;
    if (at == 64 || ktf_sequence == UINT32_MAX) {
        LeaveCriticalSection(&ktf_lock);
        ktf_release_job(j);
        return 0;
    }
    j->id = ++ktf_sequence;
    ktf_jobs[at] = j;
    LeaveCriticalSection(&ktf_lock);
    return j->id;
}

static int ktf_stopped(ktf_job *j, ULONGLONG deadline) {
    return InterlockedCompareExchange(&j->canceled, 0, 0) || GetTickCount64() >= deadline;
}

static void ktf_failure(ktf_job *j, const char *message, DWORD code) {
    ktf_enter();
    if (j->canceled) {
        j->status = 4;
        snprintf(j->error, sizeof j->error, "transfer canceled");
    } else {
        j->status = 3;
        if (code)
            snprintf(j->error, sizeof j->error, "%s (WinHTTP %lu)", message, (unsigned long)code);
        else
            snprintf(j->error, sizeof j->error, "%s", message);
    }
    LeaveCriticalSection(&ktf_lock);
}

void ktf_execute(uint32_t id) {
    ktf_job *j = ktf_acquire(id);
    if (!j)
        return;
    ktf_enter();
    if (j->status != 1 || j->executing) {
        LeaveCriticalSection(&ktf_lock);
        ktf_release_job(j);
        return;
    }
    j->executing = 1;
    LeaveCriticalSection(&ktf_lock);
    HINTERNET session = NULL, connection = NULL, request = NULL;
    wchar_t *host = NULL, *target = NULL;
    unsigned char *bytes = NULL;
    size_t used = 0, room = 0;
    DWORD code = 0;
    const char *failure = "transfer failed";
    ULONGLONG deadline = GetTickCount64() + (ULONGLONG)j->timeout;
    URL_COMPONENTS url;
    memset(&url, 0, sizeof url);
    url.dwStructSize = sizeof url;
    url.dwHostNameLength = (DWORD)-1;
    url.dwUrlPathLength = (DWORD)-1;
    url.dwExtraInfoLength = (DWORD)-1;
    if (!WinHttpCrackUrl(j->url, 0, 0, &url) || (url.nScheme != INTERNET_SCHEME_HTTP && url.nScheme != INTERNET_SCHEME_HTTPS)) {
        failure = "only HTTP(S) URLs are supported";
        goto done;
    }
    host = calloc((size_t)url.dwHostNameLength + 1, sizeof *host);
    target = calloc((size_t)url.dwUrlPathLength + url.dwExtraInfoLength + 2, sizeof *target);
    if (!host || !target) {
        failure = "out of memory";
        goto done;
    }
    memcpy(host, url.lpszHostName, (size_t)url.dwHostNameLength * sizeof *host);
    if (url.dwUrlPathLength)
        memcpy(target, url.lpszUrlPath, (size_t)url.dwUrlPathLength * sizeof *target);
    else
        target[0] = L'/';
    size_t at = wcslen(target);
    if (url.dwExtraInfoLength)
        memcpy(target + at, url.lpszExtraInfo, (size_t)url.dwExtraInfoLength * sizeof *target);
    int loopback = !_wcsicmp(host, L"localhost") || !wcscmp(host, L"127.0.0.1") || !wcscmp(host, L"::1");
    session = WinHttpOpen(L"Kontur resource loader/1", loopback ? WINHTTP_ACCESS_TYPE_NO_PROXY : WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) {
        code = GetLastError();
        failure = "session creation failed";
        goto done;
    }
    /* Loopback is this process's development server, never an Internet proxy
     * destination. Preserve the OS proxy for every non-loopback hostname. */
    if (loopback) {
        WINHTTP_PROXY_INFO local;
        memset(&local, 0, sizeof local);
        local.dwAccessType = WINHTTP_ACCESS_TYPE_NO_PROXY;
        WinHttpSetOption(session, WINHTTP_OPTION_PROXY, &local, sizeof local);
    }
    /* Never disable certificate/hostname verification. SChannel uses the OS trust store. */
    if (url.nScheme == INTERNET_SCHEME_HTTPS) {
        DWORD protocols = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
#ifdef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3
        protocols |= WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
#endif
        if (!WinHttpSetOption(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &protocols, sizeof protocols)) {
            protocols = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
            if (!WinHttpSetOption(session, WINHTTP_OPTION_SECURE_PROTOCOLS, &protocols, sizeof protocols)) {
                code = GetLastError();
                failure = "TLS 1.2 unavailable";
                goto done;
            }
        }
    }
    int timeout = j->timeout < 5000 ? j->timeout : 5000;
    WinHttpSetTimeouts(session, timeout, timeout, timeout, timeout);
    connection = WinHttpConnect(session, host, url.nPort, 0);
    if (!connection) {
        code = GetLastError();
        failure = "connection failed";
        goto done;
    }
    request = WinHttpOpenRequest(connection, L"GET", target, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, url.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!request) {
        code = GetLastError();
        failure = "request creation failed";
        goto done;
    }
    DWORD redirect_policy = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    WinHttpSetOption(request, WINHTTP_OPTION_REDIRECT_POLICY, &redirect_policy, sizeof redirect_policy);
    if (ktf_stopped(j, deadline)) {
        failure = "transfer canceled or timed out";
        goto done;
    }
    if (!WinHttpSendRequest(request, *j->headers ? j->headers : WINHTTP_NO_ADDITIONAL_HEADERS, *j->headers ? (DWORD)-1 : 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) || !WinHttpReceiveResponse(request, NULL)) {
        code = GetLastError();
        failure = "HTTP(S) request failed";
        goto done;
    }
    DWORD status = 0, size = sizeof status;
    if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL)) {
        code = GetLastError();
        failure = "missing HTTP status";
        goto done;
    }
    if (status < 200 || status >= 300) {
        ktf_enter();
        snprintf(j->error, sizeof j->error, "HTTP %lu", (unsigned long)status);
        j->status = 3;
        LeaveCriticalSection(&ktf_lock);
        goto complete;
    }
    wchar_t length[64];
    size = sizeof length;
    if (WinHttpQueryHeaders(request, WINHTTP_QUERY_CONTENT_LENGTH, NULL, length, &size, NULL)) {
        wchar_t *end = NULL;
        unsigned long long n = wcstoull(length, &end, 10);
        if (end == length || *end || n > (unsigned long long)j->limit) {
            failure = "encoded resource exceeds byte limit";
            goto done;
        }
        ktf_enter();
        j->total = (uint64_t)n;
        LeaveCriticalSection(&ktf_lock);
    }
    for (;;) {
        if (ktf_stopped(j, deadline)) {
            failure = "transfer canceled or timed out";
            goto done;
        }
        unsigned char chunk[65536];
        DWORD got = 0;
        if (!WinHttpReadData(request, chunk, sizeof chunk, &got)) {
            code = GetLastError();
            failure = "HTTP body read failed";
            goto done;
        }
        if (!got)
            break;
        if ((size_t)got > (size_t)j->limit - used) {
            failure = "encoded resource exceeds byte limit";
            goto done;
        }
        if (used + got > room) {
            size_t next = room ? room * 2 : 65536;
            if (next < used + got)
                next = used + got;
            if (next > (size_t)j->limit)
                next = (size_t)j->limit;
            unsigned char *grown = realloc(bytes, next ? next : 1);
            if (!grown) {
                failure = "out of memory";
                goto done;
            }
            bytes = grown;
            room = next;
        }
        memcpy(bytes + used, chunk, got);
        used += got;
        ktf_enter();
        j->received = (uint64_t)used;
        LeaveCriticalSection(&ktf_lock);
    }
    if (ktf_stopped(j, deadline)) {
        failure = "transfer canceled or timed out";
        goto done;
    }
    if (!bytes) {
        bytes = malloc(1);
        if (!bytes) {
            failure = "out of memory";
            goto done;
        }
    }
    ktf_enter();
    if (j->canceled) {
        LeaveCriticalSection(&ktf_lock);
        failure = "transfer canceled";
        goto done;
    }
    j->data = bytes;
    bytes = NULL;
    j->size = (uint64_t)used;
    if (!j->total)
        j->total = (uint64_t)used;
    j->status = 2;
    LeaveCriticalSection(&ktf_lock);
    goto complete;
done:
    ktf_failure(j, failure, code);
complete:
    if (request)
        WinHttpCloseHandle(request);
    if (connection)
        WinHttpCloseHandle(connection);
    if (session)
        WinHttpCloseHandle(session);
    free(host);
    free(target);
    free(bytes);
    ktf_release_job(j);
}

int ktf_status(uint32_t id) {
    ktf_enter();
    ktf_job *j = ktf_find(id);
    int n = j ? j->status : 0;
    LeaveCriticalSection(&ktf_lock);
    return n;
}

static uint64_t ktf_number(uint32_t id, int field) {
    ktf_enter();
    ktf_job *j = ktf_find(id);
    uint64_t n = j ? (field == 0 ? j->received : field == 1 ? j->total
                                                            : j->size)
                   : 0;
    LeaveCriticalSection(&ktf_lock);
    return n;
}

uint64_t ktf_received(uint32_t id) {
    return ktf_number(id, 0);
}

uint64_t ktf_total(uint32_t id) {
    return ktf_number(id, 1);
}

uint64_t ktf_size(uint32_t id) {
    return ktf_number(id, 2);
}

int ktf_width(uint32_t id) {
    (void)id;
    return 0;
}

int ktf_height(uint32_t id) {
    (void)id;
    return 0;
}

int ktf_error(uint32_t id, char *buffer, int capacity) {
    if (capacity <= 0)
        return 0;
    ktf_enter();
    ktf_job *j = ktf_find(id);
    const char *s = j ? (j->error[0] ? j->error : j->status == 2 ? (j->data ? "" : "payload already taken")
                                                                 : "resource is not ready")
                      : "stale or invalid transfer";
    snprintf(buffer, (size_t)capacity, "%s", s);
    int n = (int)strlen(buffer);
    LeaveCriticalSection(&ktf_lock);
    return n;
}

unsigned char *ktf_take(uint32_t id) {
    ktf_enter();
    ktf_job *j = ktf_find(id);
    unsigned char *p = j && j->status == 2 ? j->data : NULL;
    if (p)
        j->data = NULL;
    LeaveCriticalSection(&ktf_lock);
    return p;
}

void ktf_cancel(uint32_t id) {
    ktf_enter();
    ktf_job *j = ktf_find(id);
    if (j && j->status == 1) {
        InterlockedExchange(&j->canceled, 1);
        j->status = 4;
        snprintf(j->error, sizeof j->error, "transfer canceled");
    }
    LeaveCriticalSection(&ktf_lock);
}

void ktf_close(uint32_t id) {
    ktf_job *job = NULL;
    ktf_enter();
    for (int i = 0; i < 64; i++)
        if (ktf_jobs[i] && ktf_jobs[i]->id == id) {
            job = ktf_jobs[i];
            ktf_jobs[i] = NULL;
            InterlockedExchange(&job->canceled, 1);
            break;
        }
    LeaveCriticalSection(&ktf_lock);
    ktf_release_job(job);
}
#else
uint32_t ktf_start(const char *p, const char *h, int i, int e, int d, int t) {
    (void)p;
    (void)h;
    (void)i;
    (void)e;
    (void)d;
    (void)t;
    return 0;
}

void ktf_execute(uint32_t id) {
    (void)id;
}

int ktf_status(uint32_t id) {
    (void)id;
    return 0;
}

uint64_t ktf_received(uint32_t id) {
    (void)id;
    return 0;
}

uint64_t ktf_total(uint32_t id) {
    (void)id;
    return 0;
}

uint64_t ktf_size(uint32_t id) {
    (void)id;
    return 0;
}

int ktf_width(uint32_t id) {
    (void)id;
    return 0;
}

int ktf_height(uint32_t id) {
    (void)id;
    return 0;
}

int ktf_error(uint32_t id, char *buffer, int capacity) {
    (void)id;
    if (capacity <= 0)
        return 0;
    snprintf(buffer, (size_t)capacity, "browser/Windows transfer is unavailable on this platform");
    return (int)strlen(buffer);
}

unsigned char *ktf_take(uint32_t id) {
    (void)id;
    return NULL;
}

void ktf_cancel(uint32_t id) {
    (void)id;
}

void ktf_close(uint32_t id) {
    (void)id;
}
#endif
