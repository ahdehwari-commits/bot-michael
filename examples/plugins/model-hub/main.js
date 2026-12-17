/*
 * Michael Model Hub plugin v0.2.
 * Owns the declarative plugin UI and model-administration conversation.
 * Model scanning/runtime execution are host services, never JS eval/native
 * library loading. No network access or automatic downloads.
 */
const initialState=()=>({kind:"michael-model-hub",version:2,preferredAdapter:"auto",lastScan:null,selectedModel:null});
const clean=v=>String(v??"").trim().slice(0,400);
function result(message,state=initialState()){return {message,conversation:{active:true,state}};}
function onCommand(input){
 const id=input&&input.commandId;
 const state={...initialState(),...(input&&input.state||{})};
 if(id==="modelhub.scan") return result("درخواست بررسی مدل‌های محلی ثبت شد. کاتالوگ میزبان برای خواندن پوشه مدل‌ها باید به صفحه/پل بومی متصل شود؛ در این نسخه هنوز فهرست واقعی از دستگاه خوانده نشده است. هیچ دانلودی انجام نمی‌شود.",state);
 if(id==="modelhub.test") return result("آزمایش موتور: قرارداد مسیریاب چندموتوره و کاتالوگ در کد میزبان اضافه شده‌اند؛ اما آداپتر اجرایی llama.cpp و ONNX Runtime هنوز در APK ثبت نشده‌اند. بنابراین هیچ مدلی فعلاً قابل اجرا اعلام نمی‌شود.",state);
 if(id==="modelhub.open") return result("مرکز هوش آماده مدیریت مدل‌های Llama، Qwen، mT5/T5 و سایر خانواده‌هاست. برای GGUF مسیر llama.cpp و برای گراف‌های ONNX مسیر ONNX Runtime در نظر گرفته شده؛ SafeTensors و PyTorch خام به موتور یا تبدیل سازگار نیاز دارند.",state);
 return result("فرمان مرکز هوش شناخته نشد.",state);
}
function onConversationMessage(input){
 const state={...initialState(),...(input&&input.state||{})};
 const message=clean(input&&input.message);
 if(/^(اسکن|فهرست|مدل‌های محلی|بررسی مدل‌ها)$/.test(message)) return onCommand({commandId:"modelhub.scan",state});
 if(/^(آزمایش|تست موتور|بررسی موتور)$/.test(message)) return onCommand({commandId:"modelhub.test",state});
 if(/^(وضعیت|راهنمای مدل‌ها)$/.test(message)) return onCommand({commandId:"modelhub.open",state});
 return result("می‌توانی از من بخواهی مدل‌های محلی را اسکن کنم، موتور را آزمایش کنم یا سازگاری Llama، Qwen و mT5 را بررسی کنم. در این نسخه هنوز اسکن و اجرای واقعی از رابط افزونه به پل میزبان متصل نشده است.",state);
}
globalThis.MichaelPlugin=Object.freeze({onCommand,onConversationMessage});
