#include <emscripten.h>
EM_JS(int,kp_start,(int store),{
    if(store!==6&&store!==7)return 0;
    const p=Module.konturPay={q:[],store,payments:null};
    p.push=(...fields)=>p.q.push(fields.map(x=>String(x==null?'':x).replaceAll(String.fromCharCode(9),' ').replaceAll(String.fromCharCode(10),' ').replaceAll(String.fromCharCode(13),' ')).join(String.fromCharCode(9)));
    p.error=e=>e?.message||e?.code||String(e);
    p.catalog=()=>{const result=store===6?p.payments.getCatalog():p.payments.getCatalogAsync();return result.then(rows=>{for(const x of rows){const id=store===6?x.id:x.productID;if(p.want?.length&&!p.want.includes(id))continue;p.push('PRODUCT',id,x.title,x.price,Math.round(Number(store===6?x.priceValue:x.priceAmount||0)*1e6),x.priceCurrencyCode,x.description);}});};
    p.owned=()=>{const result=store===6?p.payments.getPurchases():p.payments.getPurchasesAsync();return result.then(rows=>{for(const r of rows)p.push('OWNED',r.productID,r.purchaseToken,store===6?'':r.paymentID,store===6?rows.signature:r.signedRequest);});};
    let connect;
    if(store===6){const y=globalThis.engineYandex||globalThis.ysdk;if(y)connect=Promise.resolve(y).then(sdk=>sdk.getPayments({signed:true}));}
    else{const f=globalThis.engineFacebook||globalThis.FBInstant;if(f)connect=Promise.resolve(f).then(fb=>new Promise((resolve,reject)=>{if(!fb.payments||fb.getSupportedAPIs&&!fb.getSupportedAPIs().includes('payments.purchaseAsync')){reject(Error('Payments unavailable'));return;}fb.payments.onReady(()=>resolve(fb.payments));}));}
    if(!connect){p.push('UNAVAILABLE','Host store SDK is not initialized');return 1;}
    connect.then(payments=>{p.payments=payments;p.push('READY');if(p.want)p.catalog().catch(e=>p.push('FAILED','','catalog: '+p.error(e)));}).catch(e=>p.push('UNAVAILABLE',p.error(e)));return 1;
});
EM_JS(int,kp_call,(int op,const unsigned char *arg,int length,int consume),{
    const p=Module.konturPay;if(!p)return -1;const value=length?UTF8ToString(arg,length):'';
    if(op===1){p.want=value.split(String.fromCharCode(10)).filter(Boolean);if(p.payments)p.catalog().catch(e=>p.push('FAILED','','catalog: '+p.error(e)));return 0;}
    if(!p.payments)return -1;
    try{
        if(op===2){const action=p.store===6?p.payments.purchase({id:value}):p.payments.purchaseAsync({productID:value});Promise.resolve(action).then(r=>p.push('BOUGHT',r.productID,r.purchaseToken,p.store===6?'':r.paymentID,p.store===6?r.signature:r.signedRequest)).catch(e=>p.push(p.store===7&&e?.code==='USER_INPUT'?'CANCELED':'FAILED',value,p.error(e)));return 0;}
        if(op===3){if(consume){const action=p.store===6?p.payments.consumePurchase(value):p.payments.consumePurchaseAsync(value);Promise.resolve(action).catch(e=>p.push('FAILED','','finish: '+p.error(e)));}return 0;}
        if(op===4){p.owned().catch(e=>p.push('FAILED','','owned: '+p.error(e)));return 0;}
    }catch(e){p.push('FAILED',op===2?value:'',p.error(e));return -1;}return -1;
});
EM_JS(int,kp_next,(unsigned char *out,int capacity),{
    const p=Module.konturPay;if(!p?.q.length)return -1;const value=p.q.shift(),n=lengthBytesUTF8(value);if(n>=capacity)return capacity;stringToUTF8(value,out,capacity);return n;
});
