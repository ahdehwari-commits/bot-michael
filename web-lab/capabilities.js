/* Browser hardware inventory for Michael Web Lab. No permission prompts are issued here. */
(() => {
  'use strict';
  const $=id=>document.getElementById(id);
  const labels={
    'camera.capture':'دوربین','microphone.capture':'میکروفون','speaker.playback':'بلندگو / گفتار',
    'sensors.accelerometer':'شتاب‌سنج','sensors.gyroscope':'ژیروسکوپ','sensors.magnetometer':'قطب‌نما',
    'location.approximate':'مکان تقریبی','location.precise':'مکان دقیق',
    'bluetooth.scan':'جست‌وجوی بلوتوث','bluetooth.connect':'اتصال بلوتوث',
    'device.flashlight':'چراغ‌قوه','device.vibration':'لرزش','device.battery.read':'وضعیت باتری',
    'security.biometric.prompt':'تأیید زیست‌سنجی سیستم‌عامل'
  };
  function state(id){
    const n=navigator;
    switch(id){
      case 'camera.capture': return n.mediaDevices?.getUserMedia?'permission_required':'unsupported';
      case 'microphone.capture': return n.mediaDevices?.getUserMedia?'permission_required':'unsupported';
      case 'speaker.playback': return 'speechSynthesis' in window?'available':'unsupported';
      case 'sensors.accelerometer': return ('DeviceMotionEvent' in window||'Accelerometer' in window)?'permission_required':'unsupported';
      case 'sensors.gyroscope': return ('DeviceOrientationEvent' in window||'Gyroscope' in window)?'permission_required':'unsupported';
      case 'sensors.magnetometer': return 'Magnetometer' in window?'permission_required':'unsupported';
      case 'location.approximate': case 'location.precise': return n.geolocation?'permission_required':'unsupported';
      case 'bluetooth.scan': case 'bluetooth.connect': return n.bluetooth?.requestDevice?'permission_required':'unsupported';
      case 'device.flashlight': return 'unsupported';
      case 'device.vibration': return typeof n.vibrate==='function'?'available':'unsupported';
      case 'device.battery.read': return n.getBattery?'available':'unsupported';
      case 'security.biometric.prompt': return window.PublicKeyCredential?'permission_required':'unsupported';
      default:return 'unsupported';
    }
  }
  function labelState(value){
    return ({available:'قابل استفاده',permission_required:'نیازمند اجازه هنگام استفاده',denied:'ردشده',restricted:'محدودشده',unavailable:'موقتاً در دسترس نیست',unsupported:'پشتیبانی نمی‌شود'})[value]||value;
  }
  function render(){
    const host=$('hardwareInventory');if(!host)return;
    host.replaceChildren();
    const ids=Object.keys(labels);
    for(const id of ids){
      const row=document.createElement('div');row.className='status hardware-row';
      const name=document.createElement('span');name.textContent=labels[id]+' · '+id;
      const value=state(id);const status=document.createElement('strong');status.textContent=labelState(value);
      status.className='hardware-state '+(value==='available'?'ok':value==='permission_required'?'pending':'muted');
      row.append(name,status);host.append(row);
    }
    const ios=!('bluetooth' in navigator);
    $('hardwareNote').textContent=ios
      ?'این مرورگر API بلوتوث وب را ارائه نمی‌کند؛ در Safari آیفون افزونه‌ها نباید به Web Bluetooth متکی باشند. برای BLE واقعی به میزبان بومی iOS نیاز است.'
      :'این فهرست فقط وجود APIهای مرورگر را بررسی می‌کند؛ موجودبودن API به معنی اجازه کاربر یا کارکرد واقعی حسگر نیست. مجوزها فقط هنگام استفاده و با اقدام کاربر درخواست می‌شوند.';
  }
  function init(){if($('hardwareRefresh'))$('hardwareRefresh').addEventListener('click',render);render();}
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
  window.MichaelWebCapabilities={refresh:render,getState:state};
})();