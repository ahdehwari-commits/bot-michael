/* Browser capability broker adapter for Michael Web Lab.
 * All prompts are host-owned and must be triggered from a user gesture.
 */
(() => {
  'use strict';
  const $=id=>document.getElementById(id);
  const GRANTS='michael_web_plugin_capability_grants_v1';
  const resources=new Map();
  const labels={
    'camera.capture':'دوربین','microphone.capture':'میکروفون','speaker.playback':'بلندگو / گفتار',
    'sensors.accelerometer':'شتاب‌سنج','sensors.gyroscope':'ژیروسکوپ','sensors.magnetometer':'قطب‌نما',
    'location.approximate':'مکان تقریبی','location.precise':'مکان دقیق',
    'bluetooth.scan':'جست‌وجوی بلوتوث','bluetooth.connect':'اتصال بلوتوث',
    'device.flashlight':'چراغ‌قوه','device.vibration':'لرزش','device.battery.read':'وضعیت باتری',
    'security.biometric.prompt':'تأیید زیست‌سنجی سیستم‌عامل'
  };
  function inspect(id){
    const n=navigator;
    switch(id){
      case 'camera.capture': case 'microphone.capture': return n.mediaDevices?.getUserMedia?'permission_required':'unsupported';
      case 'speaker.playback': return 'speechSynthesis' in window?'available':'unsupported';
      case 'sensors.accelerometer': return ('DeviceMotionEvent' in window||'Accelerometer' in window)?'permission_required':'unsupported';
      case 'sensors.gyroscope': return ('DeviceOrientationEvent' in window||'Gyroscope' in window)?'permission_required':'unsupported';
      case 'sensors.magnetometer': return 'Magnetometer' in window?'permission_required':'unsupported';
      case 'location.approximate': return n.geolocation?'permission_required':'unsupported';
      case 'location.precise': return 'unsupported';
      case 'bluetooth.scan': case 'bluetooth.connect': return n.bluetooth?.requestDevice?'permission_required':'unsupported';
      case 'device.flashlight': return 'unsupported';
      case 'device.vibration': return typeof n.vibrate==='function'?'available':'unsupported';
      case 'device.battery.read': return n.getBattery?'available':'unsupported';
      case 'security.biometric.prompt': return 'unsupported';
      default:return 'unsupported';
    }
  }
  function labelState(value){
    return ({available:'قابل استفاده',permission_required:'نیازمند اجازه هنگام استفاده',denied:'ردشده',restricted:'محدودشده',unavailable:'موقتاً در دسترس نیست',unsupported:'پشتیبانی نمی‌شود'})[value]||value;
  }
  function render(){
    const host=$('hardwareInventory');if(!host)return;
    host.replaceChildren();
    for(const id of Object.keys(labels)){
      const row=document.createElement('div');row.className='status hardware-row';
      const name=document.createElement('span');name.textContent=labels[id]+' · '+id;
      const value=inspect(id),status=document.createElement('strong');
      status.textContent=labelState(value);status.className='hardware-state '+(value==='available'?'ok':value==='permission_required'?'pending':'muted');
      row.append(name,status);host.append(row);
    }
    const ios=!('bluetooth' in navigator);
    $('hardwareNote').textContent=ios
      ?'Safari آیفون Web Bluetooth ارائه نمی‌کند؛ برای BLE واقعی و کنترل ربات به میزبان بومی iOS و CoreBluetooth نیاز است. مکان دقیق و زیست‌سنجی نیز در این میزبان وب عمومی ارائه نمی‌شوند.'
      :'این فهرست فقط وجود API مرورگر را بررسی می‌کند؛ اجازه و کارکرد واقعی سخت‌افزار جداگانه و هنگام استفاده بررسی می‌شود.';
    renderActivity();
  }
  function renderActivity(){
    const active=[];
    for(const [pluginId,items] of resources.entries())for(const [id,resource] of items.entries())
      if(resource.stream||resource.device||resource.listener)active.push(pluginId+' · '+id);
    const box=$('hardwareActivity'),label=$('hardwareActivityText');
    if(box&&label){box.hidden=!active.length;label.textContent=active.length?'دسترسی فعال: '+active.join('، '):'';}
  }
  function grants(){try{return JSON.parse(localStorage.getItem(GRANTS)||'{}');}catch{return {};}}
  function saveGrants(value){localStorage.setItem(GRANTS,JSON.stringify(value));}
  async function request(manifest,id){
    const supported=manifest?.platforms?.web?.support;
    if(!['full','partial'].includes(supported))return {state:'unsupported',detail:'Plugin has no web support.'};
    const hw=manifest.hardware||{required:[],optional:[],useCases:{}};
    if(!hw.required?.includes(id)&&!hw.optional?.includes(id))return {state:'not_declared'};
    const useCase=hw.useCases?.[id];
    if(typeof useCase!=='string'||!useCase.trim())return {state:'not_declared'};
    const current=inspect(id);
    if(current==='unsupported')return {state:'unsupported'};
    const key=manifest.id+'|'+id,stored=grants();
    if(!stored[key]){
      if(!window.confirm('افزونه «'+manifest.name+'» برای این هدف درخواست دسترسی دارد:\n'+useCase+'\n\nاجازه می‌دهی؟'))
        return {state:'denied',detail:'user_consent_denied'};
      stored[key]=true;saveGrants(stored);
    }
    let pluginResources=resources.get(manifest.id);
    if(!pluginResources){pluginResources=new Map();resources.set(manifest.id,pluginResources);}
    try{
      if(id==='camera.capture'||id==='microphone.capture'){
        const stream=await navigator.mediaDevices.getUserMedia({
          video:id==='camera.capture'?{facingMode:{ideal:'environment'}}:false,
          audio:id==='microphone.capture'?true:false
        });
        const previous=pluginResources.get(id);
        previous?.stream?.getTracks().forEach(t=>t.stop());
        pluginResources.set(id,{stream});
      }else if(id==='location.approximate'){
        await new Promise((resolve,reject)=>navigator.geolocation.getCurrentPosition(
          ()=>resolve(),error=>reject(error),{enableHighAccuracy:false,timeout:12000,maximumAge:0}
        ));
      }else if(id==='bluetooth.scan'||id==='bluetooth.connect'){
        const device=await navigator.bluetooth.requestDevice({acceptAllDevices:true});
        pluginResources.set(id,{device});
      }else if(id==='sensors.accelerometer'||id==='sensors.gyroscope'){
        const EventType=id==='sensors.accelerometer'?window.DeviceMotionEvent:window.DeviceOrientationEvent;
        if(EventType&&typeof EventType.requestPermission==='function'){
          const permission=await EventType.requestPermission();
          if(permission!=='granted')return {state:'denied'};
        }
      }else if(id==='sensors.magnetometer'){
        const sensor=new Magnetometer();sensor.start();sensor.stop();
      }else if(id==='device.vibration'){
        navigator.vibrate?.(12);
      }else if(id==='device.battery.read'){
        await navigator.getBattery();
      }
      renderActivity();
      return {state:'available'};
    }catch(error){
      const name=error?.name||'';
      if(name==='NotAllowedError'||name==='SecurityError')return {state:'denied',detail:name};
      if(name==='NotFoundError'&&(id==='bluetooth.scan'||id==='bluetooth.connect'))return {state:'denied',detail:'user_cancelled'};
      if(name==='NotFoundError'||name==='NotReadableError')return {state:'unavailable',detail:name};
      if(name==='NotSupportedError')return {state:'unsupported',detail:name};
      return {state:'unavailable',detail:error?.message||String(error)};
    }
  }
  async function releasePluginResources(pluginId){
    const items=resources.get(pluginId);
    if(items)for(const item of items.values()){
      item.stream?.getTracks().forEach(track=>track.stop());
      if(item.device?.gatt?.connected)item.device.gatt.disconnect();
      if(item.listener)item.listener();
    }
    resources.delete(pluginId);renderActivity();
  }
  async function revokePluginGrants(pluginId){
    await releasePluginResources(pluginId);
    const all=grants();
    for(const key of Object.keys(all))if(key.startsWith(pluginId+'|'))delete all[key];
    saveGrants(all);
  }
  async function stopAll(){
    for(const id of [...resources.keys()])await releasePluginResources(id);
  }
  function init(){
    $('hardwareRefresh')?.addEventListener('click',render);
    $('hardwareStopAll')?.addEventListener('click',stopAll);
    $('hardwareStopAllFloating')?.addEventListener('click',stopAll);
    document.addEventListener('visibilitychange',()=>{if(document.hidden)stopAll();});
    window.addEventListener('pagehide',stopAll);
    render();
  }
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
  window.MichaelWebCapabilities={refresh:render,inspect,request,releasePluginResources,revokePluginGrants};
})();