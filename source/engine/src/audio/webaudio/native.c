#include "native.h"
#include <string.h>
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
EM_JS(void,kwa_setup,(void),{
    if(Module.konturWebAudio)return;
    const api={contexts:new Map(),serial:0,error:''};
    Module.konturWebAudio=api;
    api.id=()=>{if(api.serial>=2147483647)throw Error('Web Audio handle generation exhausted');return ++api.serial;};
    api.message=e=>String(e&&e.message||e||'Web Audio error').slice(0,1024);
    api.bump=c=>{c.revision=(c.revision+1)>>>0;if(!c.revision)c.revision=1;};
    api.fail=(c,e)=>{const text=api.message(e);api.error=text;if(c){if(c.error!==text)api.bump(c);c.error=text;}return 0;};
    api.context=id=>{const c=api.contexts.get(id);return c&&!c.closed?c:null;};
    api.asset=(c,id)=>c&&c.sounds.get(id);
    api.voice=(c,id)=>c&&c.voices.get(id);
    api.current=(c,a)=>!c.closed&&c.sounds.get(a.id)===a;
    api.stop=(c,v)=>{
        if(!v||c.voices.get(v.id)!==v)return;
        c.voices.delete(v.id);api.bump(c);
        if(v.source){v.source.onended=null;try{v.source.stop();}catch(e){}try{v.source.disconnect();}catch(e){}}
        if(v.element){v.element.onended=null;v.element.onerror=null;try{v.element.pause();v.element.removeAttribute('src');v.element.load();}catch(e){}}
        try{v.gain.disconnect();v.pan.disconnect();}catch(e){}
        v.source=null;v.element=null;
    };
    api.runStream=(c,v)=>{
        if(!v.element||!api.voice(c,v.id)||c.manual||c.background||document.hidden)return;
        try{const play=v.element.play();if(play)play.catch(e=>{if(api.voice(c,v.id)){v.blocked=true;api.fail(c,e);}});}catch(e){v.blocked=true;api.fail(c,e);}
    };
    api.update=c=>{
        const pause=c.manual||c.background||document.hidden;
        for(const v of c.voices.values())if(v.element){if(pause)v.element.pause();else api.runStream(c,v);}
        try{
            const p=pause?c.audio.suspend():c.audio.resume();
            if(p)p.catch(e=>{if(!c.closed)api.fail(c,e);});
        }catch(e){api.fail(c,e);}
    };
    api.open=(sounds,voices,bytes,encoded,rate)=>{
        let audio=null,created=null;
        try{
            if(api.contexts.size)throw Error('Web Audio context already open');
            if(Module._aout_context)throw Error('PCM mixer already owns the audio device');
            const Constructor=globalThis.AudioContext||globalThis.webkitAudioContext;
            if(!Constructor||typeof document==='undefined')throw Error('Web Audio unavailable');
            audio=rate?new Constructor({sampleRate:rate}):new Constructor();
            if(!audio.createStereoPanner)throw Error('StereoPannerNode unavailable');
            const master=audio.createGain();master.connect(audio.destination);
            const c={id:api.id(),audio,master,sounds:new Map(),keys:new Map(),voices:new Map(),soundLimit:sounds,voiceLimit:voices,byteLimit:bytes,encodedLimit:encoded,used:0,pendingEncoded:0,inFlight:0,loading:0,queue:[],revision:1,manual:false,background:false,volume:1,closed:false,error:''};
            created=c;api.contexts.set(c.id,c);
            c.audio.onstatechange=()=>{if(c.audio.state==='closed'&&!c.closed)api.close(c.id);else if(!c.closed)api.bump(c);};
            c.unlock=()=>{if(!c.manual)api.update(c);};
            c.visible=()=>api.update(c);
            document.addEventListener('pointerdown',c.unlock,true);
            document.addEventListener('keydown',c.unlock,true);
            document.addEventListener('visibilitychange',c.visible);
            api.error='';
            if(document.hidden)api.update(c);
            return c.id;
        }catch(e){if(created&&api.contexts.has(created.id))try{api.close(created.id);}catch(ignored){}else if(audio)try{audio.close().catch(()=>{});}catch(ignored){}return api.fail(null,e);}
    };
    api.release=(c,a)=>{
        if(!a||!api.current(c,a))return;
        c.sounds.delete(a.id);c.keys.delete(a.key);if(a.state===1)c.loading--;api.bump(c);
        if(a.abort)a.abort.abort();
        if(a.element){a.element.onloadedmetadata=null;a.element.onerror=null;try{a.element.pause();a.element.removeAttribute('src');a.element.load();}catch(e){}}
        for(const v of Array.from(c.voices.values()))if(v.sound===a.id)api.stop(c,v);
        c.used-=a.bytes;a.bytes=0;a.buffer=null;a.input=null;
    };
    api.close=id=>{
        const c=api.context(id);if(!c)return;
        c.closed=true;c.audio.onstatechange=null;api.contexts.delete(id);
        document.removeEventListener('pointerdown',c.unlock,true);
        document.removeEventListener('keydown',c.unlock,true);
        document.removeEventListener('visibilitychange',c.visible);
        // release() checks current context only through its asset map.
        for(const a of Array.from(c.sounds.values())){
            if(a.abort)a.abort.abort();
            if(a.element){a.element.onloadedmetadata=null;a.element.onerror=null;try{a.element.pause();a.element.removeAttribute('src');a.element.load();}catch(e){}}
        }
        for(const v of Array.from(c.voices.values()))api.stop(c,v);
        for(const job of c.queue){c.pendingEncoded-=job.bytes;job.data=null;}c.queue.length=0;
        c.sounds.clear();c.keys.clear();c.used=0;c.loading=0;c.master.disconnect();
        try{const p=c.audio.close();if(p)p.catch(()=>{});}catch(e){}
    };
    api.newAsset=(c,key,stream)=>{
        const namespaced=(stream?'stream:':'buffer:')+key;
        const existing=c.keys.get(namespaced);if(existing)return c.sounds.get(existing);
        if(c.sounds.size>=c.soundLimit)throw Error('Web Audio sound pool is full');
        const a={id:api.id(),key:namespaced,stream,state:1,error:'',buffer:null,element:null,bytes:0,duration:0,channels:0,rate:0,abort:null};
        c.sounds.set(a.id,a);c.keys.set(namespaced,a.id);c.loading++;api.bump(c);return a;
    };
    api.reject=(c,a,e)=>{if(api.current(c,a)){if(a.state===1)c.loading--;a.error=api.message(e);a.state=3;api.bump(c);api.fail(c,e);}};
    api.decode=(c,a,input)=>{
        if(!api.current(c,a))return;
        if(input.byteLength>c.encodedLimit){api.reject(c,a,Error('Encoded sound exceeds memory limit'));return;}
        // The browser owns this asynchronous codec; no C PCM callback runs.
        let decoding;try{decoding=c.audio.decodeAudioData(input);}catch(e){api.reject(c,a,e);return;}
        return decoding.then(buffer=>{
            if(!api.current(c,a))return;
            const bytes=buffer.length*buffer.numberOfChannels*4;
            if(!Number.isSafeInteger(bytes)||bytes>c.byteLimit-c.used)throw Error('Decoded sound exceeds retained PCM budget');
            a.buffer=buffer;a.bytes=bytes;c.used+=bytes;a.duration=buffer.duration;a.channels=buffer.numberOfChannels;a.rate=buffer.sampleRate;a.state=2;c.loading--;api.bump(c);
        }).catch(e=>api.reject(c,a,e));
    };
    api.read=async(c,a,url)=>{
        try{
            let local=null;
            if(typeof FS!=='undefined'){
                for(const path of [url,'assets/'+url])try{if(FS.analyzePath(path).exists){local=FS.readFile(path);break;}}catch(e){}
            }
            if(local){if(local.byteLength>c.encodedLimit)throw Error('Encoded sound exceeds memory limit');await api.decode(c,a,local.buffer.slice(local.byteOffset,local.byteOffset+local.byteLength));return;}
            const address=new URL(url,document.baseURI);
            if(!['https:','http:','blob:','data:'].includes(address.protocol))throw Error('Unsupported sound URL protocol');
            const abort=new AbortController();a.abort=abort;
            const response=await fetch(address.href,{signal:abort.signal,credentials:'same-origin'});
            if(!response.ok)throw Error('Sound HTTP '+response.status);
            const length=Number(response.headers.get('content-length'));
            if(Number.isFinite(length)&&length>c.encodedLimit)throw Error('Encoded sound exceeds memory limit');
            let data;
            if(response.body&&response.body.getReader){
                const reader=response.body.getReader(),parts=[];let used=0;
                try{for(;;){const r=await reader.read();if(r.done)break;used+=r.value.byteLength;if(used>c.encodedLimit)throw Error('Encoded sound exceeds memory limit');parts.push(r.value);}}
                catch(e){await reader.cancel().catch(()=>{});throw e;}
                data=new Uint8Array(used);let at=0;for(const part of parts){data.set(part,at);at+=part.byteLength;}
                data=data.buffer;
            }else{data=await response.arrayBuffer();if(data.byteLength>c.encodedLimit)throw Error('Encoded sound exceeds memory limit');}
            a.abort=null;await api.decode(c,a,data);
        }catch(e){if(a.abort){a.abort.abort();a.abort=null;}api.reject(c,a,e);}
    };
    // Bound fetch/decode concurrency independently of rendering. The queue
    // holds only URL strings or explicitly budgeted input copies.
    api.drain=c=>{
        if(c.closed)return;
        while(c.inFlight<2&&c.queue.length){
            const job=c.queue.shift();
            if(!api.current(c,job.asset)){c.pendingEncoded-=job.bytes;continue;}
            c.inFlight++;
            (async()=>{try{
                if(job.data)await api.decode(c,job.asset,job.data);
                else await api.read(c,job.asset,job.url);
            }catch(e){api.reject(c,job.asset,e);}finally{
                c.pendingEncoded-=job.bytes;job.data=null;c.inFlight--;api.drain(c);
            }})();
        }
    };
    api.load=(id,key,url,stream)=>{
        const c=api.context(id);if(!c)return api.fail(null,Error('Closed Web Audio context'));
        let created=null;
        try{
            const namespaced=(stream?'stream:':'buffer:')+key;
            if(c.keys.has(namespaced))return c.keys.get(namespaced);
            const a=api.newAsset(c,key,!!stream);created=a;
            if(!stream){c.queue.push({asset:a,url,bytes:0,data:null});api.drain(c);return a.id;}
            const address=new URL(url,document.baseURI);
            if(!['https:','http:','blob:'].includes(address.protocol))throw Error('Unsupported streaming sound URL');
            const element=new Audio();element.crossOrigin='anonymous';element.preload='metadata';a.element=element;a.url=address.href;
            element.onloadedmetadata=()=>{if(api.current(c,a)){a.duration=Number.isFinite(element.duration)?element.duration:0;if(a.state===1)c.loading--;a.state=2;api.bump(c);}};
            element.onerror=()=>api.reject(c,a,Error('Streaming sound could not be loaded'));
            element.src=a.url;element.load();return a.id;
        }catch(e){if(created)api.release(c,created);return api.fail(c,e);}
    };
    api.loadData=(id,key,pointer,bytes)=>{
        const c=api.context(id);if(!c)return api.fail(null,Error('Closed Web Audio context'));
        try{
            const existing=c.keys.get('buffer:'+key);if(existing)return existing;
            if(bytes<=0||bytes>c.encodedLimit)throw Error('Encoded sound exceeds memory limit');
            if(bytes>c.encodedLimit*2-c.pendingEncoded)throw Error('Pending sound input budget exhausted');
            const input=HEAPU8.slice(pointer,pointer+bytes).buffer;
            const a=api.newAsset(c,key,false);c.pendingEncoded+=bytes;
            c.queue.push({asset:a,url:null,bytes,data:input});api.drain(c);return a.id;
        }catch(e){return api.fail(c,e);}
    };
    api.position=(c,v)=>{
        if(v.element)return v.element.currentTime||0;
        let value=v.offset+(c.audio.currentTime-v.started)*v.pitch;
        if(v.loop&&v.duration>0)value%=v.duration;
        return Math.max(0,Math.min(value,v.duration));
    };
    api.play=(id,sound,volume,pitch,pan,loop)=>{
        const c=api.context(id),a=api.asset(c,sound);
        if(!c||!a||a.state!==2)return api.fail(c,Error('Sound is not ready'));
        if(c.voices.size>=c.voiceLimit)return api.fail(c,Error('Web Audio voice pool is full'));
        let gain=null,panner=null,source=null,element=null,v=null;
        try{
            gain=c.audio.createGain();panner=c.audio.createStereoPanner();gain.gain.value=volume;panner.pan.value=pan;gain.connect(panner);panner.connect(c.master);
            if(a.stream){element=new Audio();element.crossOrigin='anonymous';element.preload='auto';element.loop=!!loop;element.playbackRate=pitch;element.src=a.url;source=c.audio.createMediaElementSource(element);}
            else{source=c.audio.createBufferSource();source.buffer=a.buffer;source.loop=!!loop;source.playbackRate.value=pitch;}
            source.connect(gain);
            v={id:api.id(),sound,source,element,gain,pan:panner,pitch,loop:!!loop,offset:0,started:c.audio.currentTime,duration:a.duration,blocked:false};c.voices.set(v.id,v);api.bump(c);
            if(element){element.onended=()=>api.stop(c,v);element.onerror=()=>{api.fail(c,Error('Streaming playback failed'));api.stop(c,v);};api.runStream(c,v);}
            else{source.onended=()=>api.stop(c,v);source.start();}
            return v.id;
        }catch(e){if(v)api.stop(c,v);else{try{if(source)source.disconnect();if(gain)gain.disconnect();if(panner)panner.disconnect();if(element)element.pause();}catch(ignored){}}return api.fail(c,e);}
    };
    api.change=(id,voice,volume,pitch,pan)=>{
        const c=api.context(id),v=api.voice(c,voice);if(!v)return false;
        try{
            v.offset=api.position(c,v);v.started=c.audio.currentTime;v.pitch=pitch;
            v.gain.gain.setValueAtTime(volume,c.audio.currentTime);v.pan.pan.setValueAtTime(pan,c.audio.currentTime);
            if(v.element)v.element.playbackRate=pitch;else v.source.playbackRate.setValueAtTime(pitch,c.audio.currentTime);
            return true;
        }catch(e){api.fail(c,e);return false;}
    };
});
EM_JS(uint32_t,kwa_js_open,(int sounds,int voices,int bytes,int encoded,int rate),{ return Module.konturWebAudio.open(sounds, voices, bytes, encoded, rate);});
EM_JS(void,kwa_close,(uint32_t context),{ Module.konturWebAudio.close(context);});
EM_JS(int,kwa_valid,(uint32_t context),{const c=Module.konturWebAudio.context(context);return !!c&&c.audio.state!=='closed';});
EM_JS(uint32_t,kwa_load,(uint32_t context,const char *key,const char *url,int stream),{ return Module.konturWebAudio.load(context, UTF8ToString(key), UTF8ToString(url), stream);});
EM_JS(uint32_t,kwa_load_data,(uint32_t context,const char *key,const void *data,int bytes),{ return Module.konturWebAudio.loadData(context, UTF8ToString(key), data, bytes);});
EM_JS(int,kwa_status,(uint32_t context,uint32_t sound),{const a=Module.konturWebAudio.asset(Module.konturWebAudio.context(context),sound);return a?a.state:0;});
EM_JS(int,kwa_error,(uint32_t context,uint32_t sound,char *buffer,int capacity),{
    const api=Module.konturWebAudio,c=api&&api.context(context),a=api&&api.asset(c,sound),message=sound?(a?a.error:'Stale Web Audio sound'):((c&&c.error)||(api&&api.error)||'Web Audio unavailable');
    if(capacity<=0)return 0;return stringToUTF8(message,buffer,capacity);
});
EM_JS(double,kwa_duration,(uint32_t context,uint32_t sound),{const a=Module.konturWebAudio.asset(Module.konturWebAudio.context(context),sound);return a?a.duration:0;});
EM_JS(int,kwa_channels,(uint32_t context,uint32_t sound),{const a=Module.konturWebAudio.asset(Module.konturWebAudio.context(context),sound);return a?a.channels:0;});
EM_JS(int,kwa_rate,(uint32_t context,uint32_t sound),{const a=Module.konturWebAudio.asset(Module.konturWebAudio.context(context),sound);return a?a.rate:0;});
EM_JS(int,kwa_bytes,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c?c.used:0;});
EM_JS(int,kwa_pending,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c&&c.loading>0;});
EM_JS(uint32_t,kwa_revision,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c?c.revision:0;});
EM_JS(void,kwa_release,(uint32_t context,uint32_t sound),{const api=Module.konturWebAudio,c=api.context(context);if(c)api.release(c,api.asset(c,sound));});
EM_JS(uint32_t,kwa_play,(uint32_t context,uint32_t sound,float volume,float pitch,float pan,int loop),{ return Module.konturWebAudio.play(context, sound, volume, pitch, pan, loop);});
EM_JS(int,kwa_change,(uint32_t context,uint32_t voice,float volume,float pitch,float pan),{ return Module.konturWebAudio.change(context, voice, volume, pitch, pan);});
EM_JS(void,kwa_stop,(uint32_t context,uint32_t voice),{const api=Module.konturWebAudio,c=api.context(context);if(c)api.stop(c,api.voice(c,voice));});
EM_JS(int,kwa_playing,(uint32_t context,uint32_t voice),{const api=Module.konturWebAudio;return !!api.voice(api.context(context),voice);});
EM_JS(double,kwa_position,(uint32_t context,uint32_t voice),{const api=Module.konturWebAudio,c=api.context(context),v=api.voice(c,voice);return v?api.position(c,v):0;});
EM_JS(void,kwa_volume,(uint32_t context,float volume),{const c=Module.konturWebAudio.context(context);if(c&&c.volume!==volume){c.volume=volume;c.master.gain.setValueAtTime(volume,c.audio.currentTime);Module.konturWebAudio.bump(c);}});
EM_JS(float,kwa_get_volume,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c?c.volume:0;});
EM_JS(void,kwa_pause,(uint32_t context,int paused),{const api=Module.konturWebAudio,c=api.context(context);if(c){if(c.manual!==!!paused){c.manual=!!paused;api.bump(c);}api.update(c);}});
EM_JS(int,kwa_paused,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c?c.manual:1;});
EM_JS(void,kwa_background,(uint32_t context,int background),{const api=Module.konturWebAudio,c=api.context(context);if(c){if(c.background!==!!background){c.background=!!background;api.bump(c);}api.update(c);}});
EM_JS(int,kwa_suspended,(uint32_t context),{const c=Module.konturWebAudio.context(context);return !c||c.manual||c.background||document.hidden||c.audio.state!=='running';});
EM_JS(int,kwa_resume,(uint32_t context),{const api=Module.konturWebAudio,c=api.context(context);if(!c)return 0;if(c.manual){c.manual=false;api.bump(c);}api.update(c);return 1;});
EM_JS(int,kwa_sample_rate,(uint32_t context),{const c=Module.konturWebAudio.context(context);return c?c.audio.sampleRate:0;});

uint32_t kwa_open(int sounds, int voices, int bytes, int encoded, int sample_rate) {
    kwa_setup();
    return kwa_js_open(sounds, voices, bytes, encoded, sample_rate);
}
#else
uint32_t kwa_open(int s, int v, int b, int e, int r) {
    (void)s;
    (void)v;
    (void)b;
    (void)e;
    (void)r;
    return 0;
}

void kwa_close(uint32_t c) {
    (void)c;
}

int kwa_valid(uint32_t c) {
    (void)c;
    return 0;
}

uint32_t kwa_load(uint32_t c, const char *k, const char *u, int s) {
    (void)c;
    (void)k;
    (void)u;
    (void)s;
    return 0;
}

uint32_t kwa_load_data(uint32_t c, const char *k, const void *d, int b) {
    (void)c;
    (void)k;
    (void)d;
    (void)b;
    return 0;
}

int kwa_status(uint32_t c, uint32_t s) {
    (void)c;
    (void)s;
    return 0;
}

int kwa_error(uint32_t c, uint32_t s, char *buffer, int n) {
    (void)c;
    (void)s;
    const char *m = "browser-native audio is available only on web";
    if (n <= 0)
        return 0;
    size_t z = strlen(m);
    if (z >= (size_t)n)
        z = (size_t)n - 1;
    memcpy(buffer, m, z);
    buffer[z] = 0;
    return (int)z;
}

double kwa_duration(uint32_t c, uint32_t s) {
    (void)c;
    (void)s;
    return 0;
}

int kwa_channels(uint32_t c, uint32_t s) {
    (void)c;
    (void)s;
    return 0;
}

int kwa_rate(uint32_t c, uint32_t s) {
    (void)c;
    (void)s;
    return 0;
}

int kwa_bytes(uint32_t c) {
    (void)c;
    return 0;
}

int kwa_pending(uint32_t c) {
    (void)c;
    return 0;
}

uint32_t kwa_revision(uint32_t c) {
    (void)c;
    return 0;
}

void kwa_release(uint32_t c, uint32_t s) {
    (void)c;
    (void)s;
}

uint32_t kwa_play(uint32_t c, uint32_t s, float v, float p, float n, int l) {
    (void)c;
    (void)s;
    (void)v;
    (void)p;
    (void)n;
    (void)l;
    return 0;
}

int kwa_change(uint32_t c, uint32_t s, float v, float p, float n) {
    (void)c;
    (void)s;
    (void)v;
    (void)p;
    (void)n;
    return 0;
}

void kwa_stop(uint32_t c, uint32_t v) {
    (void)c;
    (void)v;
}

int kwa_playing(uint32_t c, uint32_t v) {
    (void)c;
    (void)v;
    return 0;
}

double kwa_position(uint32_t c, uint32_t v) {
    (void)c;
    (void)v;
    return 0;
}

void kwa_volume(uint32_t c, float v) {
    (void)c;
    (void)v;
}

float kwa_get_volume(uint32_t c) {
    (void)c;
    return 0;
}

void kwa_pause(uint32_t c, int p) {
    (void)c;
    (void)p;
}

int kwa_paused(uint32_t c) {
    (void)c;
    return 1;
}

void kwa_background(uint32_t c, int p) {
    (void)c;
    (void)p;
}

int kwa_suspended(uint32_t c) {
    (void)c;
    return 1;
}

int kwa_resume(uint32_t c) {
    (void)c;
    return 0;
}

int kwa_sample_rate(uint32_t c) {
    (void)c;
    return 0;
}
#endif
