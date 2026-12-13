module.exports = async function handler(req, res) {
 if(req.method!=="POST"){res.setHeader("Allow","POST");return res.status(405).end();}
 const origin=String(req.headers.origin||""),host=String(req.headers.host||"");
 if(origin&&!origin.endsWith("//"+host))return res.status(403).json({error:"Origin not allowed"});
 const body=req.body||{},allowed=new Set(["audio_unlocked","audio_unlock_failed","voice_session_started","voice_session_stopped","wake_recognition_unsupported","wake_start_error","wake_speech_detected","wake_word_matched","wake_command_armed","wake_command_dispatched","wake_recognition_error","wake_listening_started","wake_restart_scheduled","chat_request_started","chat_response_received","chat_request_failed","tts_local_capability","tts_playback_started","tts_playback_ended","tts_audio_element_error","tts_playback_failed"]);
 const event=typeof body.event==="string"?body.event.slice(0,48):"";
 if(!allowed.has(event))return res.status(400).json({error:"Invalid event"});
 const d=body.details&&typeof body.details==="object"?body.details:{},safe={};
 for(const k of ["status","durationMs","characters","historyCount","bytes","mime","model","error","name","message","ua","platform","language","lang","provider","reason","voiceCount","persianVoiceCount","selectedVoice","selectedLanguage","armed","commandCharacters","mode"]){const v=d[k];if(typeof v==="string")safe[k]=v.slice(0,220);else if(typeof v==="number"&&Number.isFinite(v))safe[k]=v;}
 console.log("[MICHAEL_DIAG]",JSON.stringify({event,details:safe,at:new Date().toISOString()}));
 return res.status(204).end();
};
