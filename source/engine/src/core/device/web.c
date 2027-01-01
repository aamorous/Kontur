#include <emscripten.h>
EM_JS(void,kd_web_info,(unsigned char *model,unsigned char *language,float *values,float *battery,int *status),{
    stringToUTF8(navigator.userAgentData?.platform||navigator.platform||'',model,128);stringToUTF8(navigator.language||'',language,32);
    const p=values>>2;HEAPF32[p]=matchMedia('(prefers-color-scheme: dark)').matches?1:0;HEAPF32[p+5]=(navigator.deviceMemory||0)*1024;
    const ratio=devicePixelRatio||1;HEAPF32[p+9]=Math.round((screen.width||0)*ratio);HEAPF32[p+10]=Math.round((screen.height||0)*ratio);
    const s=status>>2;HEAP32[s+2]=typeof navigator.onLine==='boolean'?(navigator.onLine?1:0):-1;HEAP32[s+3]=/Android|iPhone|iPad|iPod/i.test(navigator.userAgent)?1:0;
    let b=Module.konturBattery;if(!b){b=Module.konturBattery={asked:true,value:null};try{navigator.getBattery?.().then(value=>{b.value=value;}).catch(()=>{});}catch(e){}}
    if(b.value){HEAPF32[battery>>2]=b.value.level;HEAP32[s]=b.value.charging?1:0;HEAP32[s+1]=1;}
});

void kd_query(kd_info *o) {
    kd_defaults(o);
    int status[4] = {0, 0, -1, 0};
    kd_web_info(o->model, o->language, o->values, &o->battery, status);
    o->charging = status[0];
    o->battery_known = status[1];
    o->online = status[2];
    o->mobile = status[3];
}

EM_JS(int,kd_motion,(int on),{
    let m=Module.konturMotion;if(!m){
        m=Module.konturMotion={on:false,known:false,values:[0,0,0,0,0,0],listening:false};
        m.event=e=>{if(!m.on)return;const a=e.accelerationIncludingGravity,r=e.rotationRate;if(a&&a.x!==null&&Number.isFinite(a.x)&&Number.isFinite(a.y)&&Number.isFinite(a.z)){m.values[0]=a.x/9.80665;m.values[1]=a.y/9.80665;m.values[2]=a.z/9.80665;m.known=true;}if(r){const d=Math.PI/180;m.values[3]=(r.beta||0)*d;m.values[4]=(r.gamma||0)*d;m.values[5]=(r.alpha||0)*d;}};
        m.listen=()=>{if(m.on&&!m.listening){window.addEventListener('devicemotion',m.event);m.listening=true;}};
        m.unask=()=>{document.removeEventListener('pointerup',m.ask,true);document.removeEventListener('keydown',m.ask,true);};
        m.ask=()=>{m.unask();try{DeviceMotionEvent.requestPermission().then(p=>{if(p==='granted'){m.granted=true;if(m.on){m.unask();m.listen();}}}).catch(()=>{});}catch(e){}};m.epoch=0;
    }
    if(!!on===m.on)return typeof DeviceMotionEvent!=='undefined'?1:0;
    m.epoch++;m.on=!!on;m.known=false;m.unask();if(!on){if(m.listening)window.removeEventListener('devicemotion',m.event);m.listening=false;return 1;}
    if(typeof DeviceMotionEvent==='undefined')return 0;
    if(m.granted)m.listen();else if(typeof DeviceMotionEvent.requestPermission==='function'){document.addEventListener('pointerup',m.ask,true);document.addEventListener('keydown',m.ask,true);}else m.listen();return 1;
});
EM_JS(int,kd_motion_read,(float *out),{const m=Module.konturMotion;if(!m?.on||!m.known)return 0;const p=out>>2;for(let i=0;i<6;i++)HEAPF32[p+i]=m.values[i];return 1;});
EM_JS(int,kd_vibrate,(int milliseconds),{try{return navigator.vibrate&&navigator.vibrate(milliseconds)?1:0;}catch(e){return 0;}});
EM_JS(int,kd_notify_allowed,(void),{if(typeof Notification==='undefined')return -1;return Notification.permission==='granted'?1:0;});
EM_JS(void,kd_notify_ask,(void),{try{if(typeof Notification!=='undefined'&&Notification.permission==='default')Notification.requestPermission().catch(()=>{});}catch(e){}});
EM_JS(int,kd_notify,(int id,const unsigned char *title,int nt,const unsigned char *text,int nx,float seconds),{
    if(typeof Notification==='undefined'||Notification.permission!=='granted')return 0;
    const all=Module.konturNotifications||(Module.konturNotifications=new Map());if(!all.has(id)&&all.size>=64)return 0;const old=all.get(id);if(old){clearTimeout(old.timer);old.notification?.close();}
    const item={title:UTF8ToString(title,nt),body:UTF8ToString(text,nx),until:Date.now()+seconds*1000};all.set(id,item);
    const fire=()=>{if(all.get(id)!==item)return;const left=item.until-Date.now();if(left>1){item.timer=setTimeout(fire,Math.min(left,2147483647));return;}
        const opts={body:item.body,tag:'kontur-'+id};
        const show=()=>{if(all.get(id)===item)try{item.notification=new Notification(item.title,opts);}catch(e){}};
        if(navigator.serviceWorker?.getRegistration)navigator.serviceWorker.getRegistration().then(r=>{if(all.get(id)!==item)return;if(r?.active)return r.showNotification(item.title,opts);show();}).catch(show);
        else show();
    };item.timer=setTimeout(fire,Math.min(seconds*1000,2147483647));return 1;
});
EM_JS(void,kd_notify_cancel,(int id),{const all=Module.konturNotifications,item=all?.get(id);if(item){clearTimeout(item.timer);item.notification?.close();all.delete(id);}try{navigator.serviceWorker?.getRegistration().then(r=>r?.getNotifications({tag:'kontur-'+id})).then(ns=>ns?.forEach(n=>n.close())).catch(()=>{});}catch(e){}});
