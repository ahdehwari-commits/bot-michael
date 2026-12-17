# مرکز هوش مایکل (Model Hub)

Model Hub برای مدیریت چند خانواده و چند قالب مدل طراحی شده است؛ نه فقط GGUF. رابط مدیریتی در خود افزونه تعریف می‌شود و از اجزای declarative افزونه استفاده می‌کند.

## خانواده‌ها و مسیر اجرا

| خانواده | قالب‌های متداول | مسیر اجرایی مورد نظر |
|---|---|---|
| Llama | GGUF، SafeTensors، PyTorch | llama.cpp برای GGUF سازگار؛ runtime اختصاصی برای checkpoint خام |
| Qwen | GGUF، SafeTensors، PyTorch | llama.cpp برای معماری/نسخه پشتیبانی‌شده؛ runtime اختصاصی برای checkpoint خام |
| mT5 / T5 | SafeTensors، PyTorch، ONNX | ONNX Runtime با گراف encoder و decoder سازگار یا runtime مخصوص Transformers |
| سایر مدل‌ها | ONNX و قالب‌های مخصوص خانواده | آداپتر وظیفه‌محور و معماری‌محور |

## تشخیص قالب با اجرای مدل فرق دارد
- GGUF: کاتالوگ، سربرگ و metadata معماری را می‌خواند؛ سپس مسیر llama.cpp را پیشنهاد می‌کند.
- ONNX: فقط وقتی قابل اجراست که گراف‌ها، tokenizer، پیش‌پردازش/پس‌پردازش و عملگرهای لازم موجود باشند.
- SafeTensors و PyTorch `.bin/.pt/.pth`: فرمت ذخیره وزن‌اند، نه موتور اجرای مستقل اندروید. به runtime سازگار یا export/تبدیل نیاز دارند.
- mT5 یک مدل encoder-decoder برای text-to-text است و نباید مانند مدل causal chat با آن رفتار شود.

## آنچه در مخزن اضافه شده
- `mobile/lib/ai_models/michael_model_catalog.dart`: اسکن read-only پوشه مدل‌ها، تشخیص GGUF/ONNX/SafeTensors/PyTorch، خواندن محدود `config.json` و طبقه‌بندی task.
- `mobile/lib/ai_models/michael_gguf_metadata.dart`: خواندن محدود metadata سربرگ GGUF بدون خواندن tensorها.
- `mobile/lib/ai_models/michael_model_runtime_router.dart`: قرارداد آداپترهای runtime و مسیریابی.
- `mobile/test/michael_model_catalog_test.dart`: آزمون‌های طبقه‌بندی Qwen GGUF، mT5 و checkpoint خام.

## وضعیت صادقانه اجرا
کاتالوگ و قرارداد آداپتر در کد میزبان اضافه شده‌اند؛ اما هنوز هیچ آداپتر بومی llama.cpp یا ONNX Runtime در APK ثبت نشده است. در نتیجه نسخه فعلی می‌تواند قالب/معماری را شناسایی و مسیر پیشنهادی را تعیین کند، ولی هنوز مدل را اجرا نمی‌کند. فرمان‌های افزونه نیز تا اتصال به پل میزبان، اسکن واقعی دستگاه را انجام نمی‌دهند.

هیچ مدل یا APK دانلود نشده است. اسکن فقط محلی و read-only است؛ دانلود، تبدیل، حذف و اجرای خودکار انجام نمی‌شود.
