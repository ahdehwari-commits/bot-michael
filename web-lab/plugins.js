/* Michael Web Plugin Manager v0.1 — package verification only.
 * Plugin code is intentionally NOT executed in this release.
 */
(() => {
  'use strict';
  const DB_NAME = 'michael-plugin-store-v1';
  const STORE_NAME = 'plugins';
  const TRUST_KEY = 'michael_plugin_trust_v1';
  const HOST_VERSION = '0.1.3';
  const HOST_API = '1.0.0';
  const MAX_PACKAGE = 16 * 1024 * 1024;
  const MAX_EXPANDED = 48 * 1024 * 1024;
  const MAX_FILE = 8 * 1024 * 1024;
  const MAX_FILES = 160;
  const HARDWARE = new Set([
    'camera.capture','microphone.capture','speaker.playback',
    'sensors.accelerometer','sensors.gyroscope','sensors.magnetometer',
    'location.approximate','location.precise','bluetooth.scan','bluetooth.connect',
    'device.flashlight','device.vibration','device.battery.read','security.biometric.prompt'
  ]);
  const PERMISSIONS = new Set([
    'voice.registerCommand','home.registerWidget','settings.registerField',
    'camera.frames.read','microphone.audio.capture','speaker.audio.play',
    'sensors.motion.read','location.read','bluetooth.scan','bluetooth.connect',
    'device.vibration','device.flashlight','robot.intent.request'
  ]);
  const $ = id => document.getElementById(id);
  const hex = bytes => Array.from(bytes, b => b.toString(16).padStart(2,'0')).join('');
  const fromHex = value => {
    const s = value.trim().replace(/^0x/i,'').replace(/\s+/g,'');
    if (!/^(?:[a-f0-9]{2})+$/i.test(s)) throw new Error('کلید باید رشته hex با طول زوج باشد.');
    return Uint8Array.from(s.match(/.{2}/g), x => parseInt(x,16));
  };
  const text = bytes => new TextDecoder('utf-8',{fatal:true}).decode(bytes);
  const concat = (...arrays) => {
    const out = new Uint8Array(arrays.reduce((n,a)=>n+a.length,0));
    let offset=0; for(const a of arrays){out.set(a,offset);offset+=a.length;} return out;
  };
  const compare = (a,b) => {
    const x=a.split('.').map(Number),y=b.split('.').map(Number);
    for(let i=0;i<3;i++){if(x[i]!==y[i])return x[i]-y[i];}return 0;
  };
  function version(value, field) {
    if(typeof value!=='string'||!/^\d+\.\d+\.\d+$/.test(value)) throw new Error(field+' باید نسخه x.y.z باشد.');
    return value;
  }
  function maxAllows(current, maximum) {
    if(!maximum)return true;
    if(/^\d+\.x$/.test(maximum))return Number(current.split('.')[0])<=Number(maximum.split('.')[0]);
    return compare(current,version(maximum,'حداکثر نسخه'))<=0;
  }
  function safePath(input) {
    const p=input.replace(/\\/g,'/').replace(/\/+$/,'');
    if(!p||p.startsWith('/')||p.includes(':')||p.includes('\0')||
      p.split('/').some(x=>!x||x==='.'||x==='..')) throw new Error('مسیر ناامن در بسته: '+input);
    return p;
  }
  function validateManifest(m) {
    if(!m||typeof m!=='object'||m.schemaVersion!==1)throw new Error('نسخه Manifest پشتیبانی نمی‌شود.');
    if(typeof m.id!=='string'||!/^[a-z0-9]+(\.[a-z0-9_-]+){2,}$/.test(m.id))throw new Error('شناسه افزونه باید reverse-domain و با حروف کوچک باشد.');
    if(typeof m.name!=='string'||!m.name.trim()||m.name.length>100)throw new Error('نام افزونه معتبر نیست.');
    if(typeof m.version!=='string'||!/^[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.test(m.version))throw new Error('نسخه افزونه باید SemVer باشد.');
    if(!m.publisher||typeof m.publisher.id!=='string'||typeof m.publisher.keyId!=='string'||
      !m.publisher.id.trim()||m.publisher.id.length>128||!/^[A-Za-z0-9._-]{1,64}$/.test(m.publisher.keyId))
      throw new Error('شناسه ناشر و کلید امضا در Manifest اجباری و محدود هستند.');
    if(!m.host||typeof m.host!=='object')throw new Error('بخش سازگاری میزبان وجود ندارد.');
    version(m.host.minVersion,'حداقل نسخه مایکل');
    if(m.host.maxVersion&&!/^\d+\.x$/.test(m.host.maxVersion))version(m.host.maxVersion,'حداکثر نسخه مایکل');
    if(m.host.maxVersion&&!maxAllows(m.host.minVersion,m.host.maxVersion))throw new Error('محدوده نسخه مایکل نامعتبر است.');
    if(m.host.minBuild!=null&&(!Number.isInteger(m.host.minBuild)||m.host.minBuild<1))throw new Error('host.minBuild معتبر نیست.');
    if(!m.api||typeof m.api!=='object')throw new Error('محدوده Host API اجباری است.');
    version(m.api.min,'حداقل API');
    if(m.api.max&&!/^\d+\.x$/.test(m.api.max))version(m.api.max,'حداکثر API');
    if(m.api.max&&!maxAllows(m.api.min,m.api.max))throw new Error('محدوده API نامعتبر است.');
    if(compare(HOST_VERSION,m.host.minVersion)<0||!maxAllows(HOST_VERSION,m.host.maxVersion))
      throw new Error('این افزونه به نسخه مایکل '+m.host.minVersion+' نیاز دارد؛ نسخه وب فعلی '+HOST_VERSION+' است.');
    if(compare(HOST_API,m.api.min)<0||!maxAllows(HOST_API,m.api.max))
      throw new Error('نسخه Host API وب با این افزونه سازگار نیست.');
    if(!m.platforms||typeof m.platforms!=='object')throw new Error('تعریف پلتفرم‌ها وجود ندارد.');
    for(const [platform,meta] of Object.entries(m.platforms)){
      if(!['android','web','ios'].includes(platform)||!meta||!['full','partial','unsupported'].includes(meta.support))
        throw new Error('تعریف پلتفرم ناشناخته یا نامعتبر است.');
    }
    if(!m.platforms.web||!['full','partial'].includes(m.platforms.web.support))
      throw new Error('این افزونه برای نسخه وب اعلام پشتیبانی نکرده است.');
    if(typeof m.entrypoint!=='string'||safePath(m.entrypoint)!==m.entrypoint)throw new Error('مسیر entrypoint معتبر نیست.');
    if(!Array.isArray(m.permissions)||m.permissions.length>40)throw new Error('فهرست مجوزها معتبر نیست.');
    for(const p of m.permissions)if(typeof p!=='string'||!PERMISSIONS.has(p))throw new Error('مجوز ناشناخته: '+p);
    const hw=m.hardware||{required:[],optional:[],useCases:{}};
    if(!Array.isArray(hw.required)||!Array.isArray(hw.optional)||!hw.useCases||typeof hw.useCases!=='object')
      throw new Error('تعریف سخت‌افزار معتبر نیست.');
    const all=[...hw.required,...hw.optional];
    if(new Set(all).size!==all.length)throw new Error('قابلیت سخت‌افزاری تکراری یا هم‌پوشان است.');
    for(const cap of all)if(!HARDWARE.has(cap))throw new Error('شناسه سخت‌افزاری ناشناخته: '+cap);
    for(const cap of all)if(typeof hw.useCases[cap]!=='string'||!hw.useCases[cap].trim())throw new Error('شرح کاربرد برای '+cap+' اجباری است.');
    if(!m.contributions||typeof m.contributions!=='object')throw new Error('بخش contributions وجود ندارد.');
    for(const key of Object.keys(m.contributions))if(!['commands','home','settings','skills'].includes(key))
      throw new Error('نوع contribution پشتیبانی نمی‌شود: '+key);
    const contributionIds=new Set();
    for(const key of Object.keys(m.contributions)){
      const items=m.contributions[key];
      if(!Array.isArray(items)||items.length>100)throw new Error('contributions.'+key+' باید آرایه محدود باشد.');
      for(const item of items){
        if(!item||typeof item!=='object'||typeof item.id!=='string'||!item.id.trim()||item.id.length>100)
          throw new Error('شناسه contribution نامعتبر است.');
        if(contributionIds.has(item.id))throw new Error('شناسه contribution تکراری است: '+item.id);
        contributionIds.add(item.id);
        const required=key==='commands'?['skill','phrases']:key==='home'?['kind','title','source']:key==='settings'?['kind','label']:['handler'];
        for(const field of required)if(item[field]==null||(typeof item[field]==='string'&&!item[field].trim()))
          throw new Error('فیلد '+field+' در contribution '+item.id+' اجباری است.');
        if(key==='commands'&&(!Array.isArray(item.phrases)||!item.phrases.length||item.phrases.length>40||item.phrases.some(x=>typeof x!=='string'||!x.trim())))
          throw new Error('عبارت‌های فرمان نامعتبر هستند.');
      }
    }
    return m;
  }

  async function readZip(file) {
    if(file.size<22||file.size>MAX_PACKAGE)throw new Error('حجم بسته خارج از محدوده مجاز است.');
    const bytes=new Uint8Array(await file.arrayBuffer()),view=new DataView(bytes.buffer);
    let eocd=-1;
    for(let i=bytes.length-22;i>=Math.max(0,bytes.length-65557);i--){
      if(view.getUint32(i,true)===0x06054b50){eocd=i;break;}
    }
    if(eocd<0)throw new Error('ساختار ZIP یا پایان‌نامه مرکزی معتبر نیست.');
    const disk=view.getUint16(eocd+4,true),centralDisk=view.getUint16(eocd+6,true);
    const diskEntries=view.getUint16(eocd+8,true),entries=view.getUint16(eocd+10,true);
    const centralSize=view.getUint32(eocd+12,true),centralOffset=view.getUint32(eocd+16,true);
    const commentLength=view.getUint16(eocd+20,true);
    if(disk||centralDisk||diskEntries!==entries||eocd+22+commentLength!==bytes.length||
      entries===0xffff||centralOffset===0xffffffff||centralSize===0xffffffff)
      throw new Error('ZIP چندبخشی، ZIP64 یا پایان‌نامه نامعتبر در این نسخه پشتیبانی نمی‌شود.');
    if(entries>MAX_FILES||centralOffset+centralSize>eocd)throw new Error('فهرست فایل‌های ZIP نامعتبر یا بیش از حد بزرگ است.');
    const files=new Map();let pos=centralOffset,total=0;
    for(let n=0;n<entries;n++){
      if(view.getUint32(pos,true)!==0x02014b50)throw new Error('ورودی فهرست ZIP خراب است.');
      const madeBy=view.getUint16(pos+4,true),flags=view.getUint16(pos+8,true),method=view.getUint16(pos+10,true);
      const compressed=view.getUint32(pos+20,true),expanded=view.getUint32(pos+24,true);
      const nameLen=view.getUint16(pos+28,true),extraLen=view.getUint16(pos+30,true),commentLen=view.getUint16(pos+32,true);
      const external=view.getUint32(pos+38,true),localOffset=view.getUint32(pos+42,true);
      if(flags&1)throw new Error('فایل رمزگذاری‌شده در بسته مجاز نیست.');
      if(!(flags&0x800))throw new Error('نام فایل‌های ZIP باید UTF-8 باشد.');
      if(![0,8].includes(method))throw new Error('روش فشرده‌سازی ZIP پشتیبانی نمی‌شود.');
      const name=text(bytes.slice(pos+46,pos+46+nameLen));
      const isDir=name.endsWith('/'),path=safePath(isDir?name.slice(0,-1):name);
      const unixMode=(external>>>16)&0xf000;
      if(madeBy>>>8===3&&unixMode===0xa000)throw new Error('پیوند نمادین در بسته مجاز نیست.');
      if(expanded>MAX_FILE)throw new Error('یکی از فایل‌های افزونه بیش از حد بزرگ است.');
      total+=expanded;if(total>MAX_EXPANDED)throw new Error('حجم بازشده بسته بیش از حد مجاز است.');
      if(!isDir&&files.has(path))throw new Error('مسیر تکراری در بسته: '+path);
      const next=pos+46+nameLen+extraLen+commentLen;
      if(next>centralOffset+centralSize)throw new Error('مرز فهرست ZIP نامعتبر است.');
      if(!isDir){
        if(localOffset+30>centralOffset||view.getUint32(localOffset,true)!==0x04034b50)throw new Error('سرآیند فایل ZIP معتبر نیست.');
        const localFlags=view.getUint16(localOffset+6,true),localMethod=view.getUint16(localOffset+8,true);
        const localNameLen=view.getUint16(localOffset+26,true),localExtraLen=view.getUint16(localOffset+28,true);
        const localName=text(bytes.slice(localOffset+30,localOffset+30+localNameLen));
        if(localName!==name||localFlags!==flags||localMethod!==method)throw new Error('اطلاعات سرآیند محلی و مرکزی ZIP هم‌خوان نیست.');
        const dataStart=localOffset+30+localNameLen+localExtraLen,dataEnd=dataStart+compressed;
        if(dataEnd>centralOffset)throw new Error('داده فایل از محدوده ZIP خارج شده است.');
        let content=bytes.slice(dataStart,dataEnd);
        if(method===8){
          if(typeof DecompressionStream==='undefined')throw new Error('این مرورگر بازکردن ZIP فشرده را پشتیبانی نمی‌کند؛ بسته STORE لازم است.');
          try{
            const reader=new Blob([content]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
            const chunks=[];let totalOut=0;
            while(true){
              const part=await reader.read();if(part.done)break;
              totalOut+=part.value.length;
              if(totalOut>expanded||totalOut>MAX_FILE){await reader.cancel();throw new Error('حجم واقعی فایل فشرده از حد اعلام‌شده بیشتر است.');}
              chunks.push(part.value);
            }
            content=concat(...chunks);
          }catch(error){if(error&&error.message&&error.message.includes('حجم واقعی'))throw error;throw new Error('بازکردن یکی از فایل‌های فشرده ZIP ناموفق بود.');}
        }
        if(content.length!==expanded)throw new Error('اندازه فایل پس از بازکردن ZIP صحیح نیست.');
        files.set(path,content);
      }
      pos=next;
    }
    return files;
  }

  async function verifyPackage(file) {
    const files=await readZip(file);
    const manifestBytes=files.get('manifest.json'),checksumsBytes=files.get('checksums.json'),signature=files.get('signature.ed25519');
    if(!manifestBytes||!checksumsBytes||!signature)throw new Error('manifest.json، checksums.json یا signature.ed25519 وجود ندارد.');
    const manifest=validateManifest(JSON.parse(text(manifestBytes)));
    if(!files.has(manifest.entrypoint))throw new Error('فایل entrypoint در بسته وجود ندارد.');
    const checksums=JSON.parse(text(checksumsBytes));
    if(!checksums||typeof checksums!=='object'||Array.isArray(checksums))throw new Error('checksums.json معتبر نیست.');
    const expected=[...files.keys()].filter(p=>p!=='checksums.json'&&p!=='signature.ed25519').sort();
    const actual=Object.keys(checksums).sort();
    if(expected.join('\n')!==actual.join('\n'))throw new Error('فهرست checksum با محتوای واقعی بسته برابر نیست.');
    for(const path of expected){
      if(typeof checksums[path]!=='string'||!/^[a-f0-9]{64}$/i.test(checksums[path]))throw new Error('SHA-256 نامعتبر برای '+path);
      const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',files.get(path)));
      if(hex(digest)!==checksums[path].toLowerCase())throw new Error('Checksum فایل '+path+' مطابقت ندارد.');
    }
    const trust=JSON.parse(localStorage.getItem(TRUST_KEY)||'[]');
    const trusted=trust.find(k=>k.publisherId===manifest.publisher.id&&k.keyId===manifest.publisher.keyId);
    if(!trusted)throw new Error('کلید ناشر مورد اعتماد نیست؛ ابتدا کلید عمومی را از منبع مستقل ثبت کن.');
    if(signature.length!==64)throw new Error('طول امضای Ed25519 باید ۶۴ بایت باشد.');
    const publicKey=await crypto.subtle.importKey('raw',fromHex(trusted.publicKeyHex),{name:'Ed25519'},false,['verify']);
    // Keep byte layout identical to the current Flutter installer: manifest bytes + LF + checksums bytes.
    const payload=concat(manifestBytes,new Uint8Array([10]),checksumsBytes);
    const valid=await crypto.subtle.verify({name:'Ed25519'},publicKey,signature,payload);
    if(!valid)throw new Error('امضای ناشر معتبر نیست.');
    return {manifest,files};
  }

  function openDb() {
    return new Promise((resolve,reject)=>{
      const request=indexedDB.open(DB_NAME,1);
      request.onupgradeneeded=()=>{if(!request.result.objectStoreNames.contains(STORE_NAME))request.result.createObjectStore(STORE_NAME,{keyPath:'key'});};
      request.onsuccess=()=>resolve(request.result);request.onerror=()=>reject(request.error);
    });
  }
  async function dbAll(){
    const db=await openDb();return new Promise((resolve,reject)=>{
      const tx=db.transaction(STORE_NAME,'readonly'),r=tx.objectStore(STORE_NAME).getAll();
      r.onsuccess=()=>resolve(r.result||[]);r.onerror=()=>reject(r.error);
    });
  }
  async function dbPut(record){
    const db=await openDb();return new Promise((resolve,reject)=>{
      const tx=db.transaction(STORE_NAME,'readwrite');tx.objectStore(STORE_NAME).put(record);
      tx.oncomplete=()=>resolve();tx.onerror=()=>reject(tx.error);
    });
  }
  async function renderInstalled(){
    const host=$('pluginInstalled');if(!host)return;
    try{
      const rows=await dbAll();
      host.replaceChildren();
      if(!rows.length){host.textContent='هنوز افزونه‌ای نصب نشده است.';return;}
      for(const item of rows.sort((a,b)=>a.manifest.name.localeCompare(b.manifest.name))){
        const card=document.createElement('div');card.className='plugin-item';
        const title=document.createElement('strong');title.textContent=item.manifest.name+' · '+item.manifest.version;
        const meta=document.createElement('div');meta.className='hint';
        const hw=item.manifest.hardware||{required:[],optional:[],useCases:{}};
        const requested=[...(hw.required||[]).map(x=>'ضروری: '+x),...(hw.optional||[]).map(x=>'اختیاری: '+x)];
        meta.textContent=item.manifest.id+' · ناشر: '+item.manifest.publisher.id+' · پشتیبانی وب: '+item.manifest.platforms.web.support+
          (requested.length?' · سخت‌افزار: '+requested.join('، '):' · بدون سخت‌افزار اعلام‌شده');
        const purposes=document.createElement('div');purposes.className='hint';
        purposes.textContent=Object.entries(hw.useCases||{}).map(([id,purpose])=>id+' ← '+purpose).join(' · ');
        const state=document.createElement('div');state.className='status';state.textContent='نصب و امضا تأیید شده؛ اجرا غیرفعال است تا محیط اجرای ایزوله و Host API آماده شود.';
        const remove=document.createElement('button');remove.className='stop';remove.textContent='حذف نسخه نصب‌شده';
        remove.onclick=async()=>{if(!confirm('نسخه '+item.manifest.version+' از افزونه حذف شود؟'))return;const db=await openDb();await new Promise((resolve,reject)=>{const tx=db.transaction(STORE_NAME,'readwrite');tx.objectStore(STORE_NAME).delete(item.key);tx.oncomplete=resolve;tx.onerror=()=>reject(tx.error);});await renderInstalled();};
        card.append(title,meta,purposes,state,remove);host.append(card);
      }
    }catch(e){host.textContent='خواندن فهرست افزونه‌ها ممکن نشد: '+e.message;}
  }
  function renderTrust(){
    const host=$('pluginTrustList');if(!host)return;
    let keys=[];try{keys=JSON.parse(localStorage.getItem(TRUST_KEY)||'[]');}catch{}
    host.replaceChildren();
    if(!keys.length){host.textContent='هنوز کلید ناشری ثبت نشده است.';return;}
    keys.forEach(k=>{
      const line=document.createElement('div');line.className='status';
      const label=document.createElement('span');label.textContent=k.publisherId+' / '+k.keyId+' · '+k.publicKeyHex.slice(0,12)+'…';
      const remove=document.createElement('button');remove.textContent='لغو اعتماد';remove.onclick=()=>{
        if(!confirm('اعتماد به این کلید لغو شود؟'))return;
        const next=keys.filter(x=>x!==k);localStorage.setItem(TRUST_KEY,JSON.stringify(next));renderTrust();
      };
      line.append(label,remove);host.append(line);
    });
  }
  async function installSelected(){
    const file=$('pluginFile').files[0];if(!file){$('pluginStatus').textContent='ابتدا فایل .mplugin را انتخاب کن.';return;}
    $('pluginInstall').disabled=true;$('pluginStatus').textContent='در حال بررسی ZIP، Manifest، checksum و امضای ناشر…';
    try{
      if(!crypto.subtle||!indexedDB)throw new Error('این مرورگر APIهای امن لازم را ندارد؛ از مرورگر به‌روز در HTTPS استفاده کن.');
      const {manifest,files}=await verifyPackage(file);
      const key=manifest.id+'@'+manifest.version;
      if((await dbAll()).some(x=>x.key===key))throw new Error('این نسخه از افزونه قبلاً نصب شده است.');
      await dbPut({key,manifest,files:Object.fromEntries([...files.entries()].map(([k,v])=>[k,v])),installedAt:Date.now(),enabled:false});
      $('pluginStatus').textContent='افزونه با موفقیت بررسی و در فضای محلی مرورگر نصب شد. اجرای کد هنوز غیرفعال است.';
      $('pluginFile').value='';await renderInstalled();
    }catch(e){$('pluginStatus').textContent='نصب انجام نشد: '+(e.message||String(e));}
    finally{$('pluginInstall').disabled=false;}
  }
  function addTrustedKey(){
    try{
      const publisherId=$('pluginPublisher').value.trim(),keyId=$('pluginKeyId').value.trim(),publicKeyHex=$('pluginPublicKey').value.trim();
      if(!publisherId||!keyId)throw new Error('شناسه ناشر و شناسه کلید لازم است.');
      const key=fromHex(publicKeyHex);if(key.length!==32)throw new Error('کلید عمومی Ed25519 باید ۳۲ بایت باشد.');
      const keys=JSON.parse(localStorage.getItem(TRUST_KEY)||'[]');
      if(keys.some(k=>k.publisherId===publisherId&&k.keyId===keyId))throw new Error('این شناسه کلید قبلاً ثبت شده است.');
      keys.push({publisherId,keyId,publicKeyHex:hex(key),addedAt:Date.now()});
      localStorage.setItem(TRUST_KEY,JSON.stringify(keys));
      $('pluginPublicKey').value='';$('pluginStatus').textContent='کلید ثبت شد. فقط کلیدی را اعتماد کن که اثرانگشت آن را از منبع مستقل ناشر بررسی کرده‌ای.';
      renderTrust();
    }catch(e){$('pluginStatus').textContent='ثبت کلید انجام نشد: '+e.message;}
  }
  function init(){
    if(!$('pluginInstall'))return;
    $('pluginInstall').addEventListener('click',installSelected);
    $('pluginTrustAdd').addEventListener('click',addTrustedKey);
    renderInstalled();renderTrust();
  }
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
  window.MichaelWebPlugins={hostVersion:HOST_VERSION,hostApiVersion:HOST_API,refresh:renderInstalled};
})();