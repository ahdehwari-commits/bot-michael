const buckets = new Map();
const ALLOWED = new Set([
  "client_error","unhandled_rejection","ui_click","button_handler_error",
  "camera_permission_requested","camera_started","camera_error","camera_stopped","sensor_permission_requested","sensor_started","sensor_permission_denied","sensor_error",
  "microphone_permission_requested","microphone_permission_granted","microphone_permission_denied",
  "voice_capture_started","voice_capture_error","voice_utterance_started","voice_utterance_stopped","voice_transcription_started","voice_transcription_received","voice_transcription_failed","voice_transcription_empty","wake_word_detected","wake_word_not_detected","wake_command_recognized",
  "wake_listening_started","wake_listening_ended","wake_speech_detected","wake_start_error",
  "wake_recognition_unsupported","wake_recognition_error","voice_session_started","voice_session_stopped","voice_session_start_failed",
  "audio_unlocked","audio_unlock_failed","chat_request_started","chat_response_received","chat_request_failed",
  "tts_request_started","tts_request_failed","tts_playback_started","tts_playback_ended","tts_audio_element_error",
  "project_log_result","project_log_failed"
]);
const SAFE_FIELDS = new Set([
  "status","durationMs","characters","historyCount","bytes","mime","model","name","message",
  "filename","line","column","error","reason","target","control","lang","secureContext","permission",
  "visibility","isTrusted","deviceEventSupported","mediaDevicesSupported","recognitionSupported","mode","transcriptCharacters","permission"
]);
const clip=(v,n=180)=>String(v).replace(/[\r\n\t]/g," ").slice(0,n);
module.exports=async function handler(req,res){
  if(req.method!=="POST"){res.setHeader("Allow","POST");return res.status(405).end();}
  const origin=String(req.headers.origin||""),host=String(req.headers.host||"");
  if(origin){try{if(new URL(origin).host!==host)return res.status(403).json({error:"Origin not allowed"});}catch{return res.status(403).json({error:"Origin not allowed"});}}
  const body=req.body||{};
  if(Buffer.byteLength(JSON.stringify(body))>6000)return res.status(413).json({error:"Payload too large"});
  const event=typeof body.event==="string"?body.event:"";
  if(!ALLOWED.has(event))return res.status(400).json({error:"Invalid event"});
  const now=Date.now(),ip=String(req.headers["x-forwarded-for"]||"unknown").split(",")[0].trim().slice(0,64);
  const bucket=buckets.get(ip)||{start:now,count:0};
  if(now-bucket.start>60000){bucket.start=now;bucket.count=0;}
  bucket.count++;buckets.set(ip,bucket);
  if(bucket.count>50)return res.status(429).json({error:"Rate limit"});
  const input=body.details&&typeof body.details==="object"&&!Array.isArray(body.details)?body.details:{},details={};
  for(const [k,v] of Object.entries(input)){if(!SAFE_FIELDS.has(k))continue;if(typeof v==="string")details[k]=clip(v);else if(typeof v==="number"&&Number.isFinite(v))details[k]=v;else if(typeof v==="boolean")details[k]=v;}
  console.log("[MICHAEL_CLIENT_DIAG]",JSON.stringify({event,details,at:new Date().toISOString()}));
  return res.status(204).end();
};
