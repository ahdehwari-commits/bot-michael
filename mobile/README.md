# Michael Mobile App — 0.3.0

This branch adds a software-only robot lab, colloquial Persian command parsing, locally stored wake aliases and custom command phrase practice. See docs/michael-0.3.0-development-plan.md. No physical hardware is controlled by the lab; Bluetooth, real camera inference and depth estimation remain unimplemented.


این پوشه، نقطه شروع برنامه بومی چندسکویی مایکل با Flutter است.

## وضعیت فعلی
- رابط اولیه فارسی و راست‌چین
- نمایش وضعیت ارتباط به‌صورت «پیکربندی‌نشده»
- دکمه‌های فرمان عمداً غیرفعال هستند
- هیچ اتصال BLE، فرمان حرکتی یا دسترسی به موتور در این نسخه وجود ندارد

## اجرای محلی
از پوشه `mobile`:

```bash
flutter pub get
flutter run
```

برای ساخت خروجی اندروید پس از نصب Flutter و Android SDK:

```bash
flutter build apk --debug
```

## مرحله لازم پیش از فعال‌سازی BLE
پیش از افزودن افزونه بلوتوث باید این موارد از کنترلر سما آریانیک تأیید شوند:
1. آیا کنترلر BLE داخلی دارد یا به واسط خارجی نیاز دارد؟
2. ورودی‌های فرمان کنترلر دقیقاً کدام‌اند؟
3. سطح ولتاژ، نوع ورودی و منطق فعال‌سازی هر ورودی چیست؟
4. در صورت BLE، شناسه سرویس و characteristic و قالب پیام چیست؟

تا وقتی این اطلاعات تأیید نشده‌اند، هیچ رله یا ماژول BLE نباید به خروجی قدرت موتورها متصل شود. رابط BLE بعداً پشت یک لایه مستقل به نام Hardware Adapter پیاده‌سازی خواهد شد.

## گفتار و هوش مصنوعی — وضعیت فعلی
- برنامه با دکمه «شروع صحبت» صدای کوتاه را ضبط می‌کند.
- فایل صوتی از مسیر امن `/api/transcribe` به Groq Whisper ارسال می‌شود؛ زبان `fa` و مدل `whisper-large-v3-turbo` است.
- متن فرمان‌های شناخته‌شده با parser محلی بررسی می‌شود؛ در این مرحله هیچ فرمانی به موتور/کنترلر ارسال نمی‌شود.
- گفت‌وگوی آزاد از مسیر `/api/chat` به `openai/gpt-oss-20b` می‌رود.
- پاسخ فارسی از Android TextToSpeech پخش می‌شود. برنامه ابتدا AvaCore (`com.github.opscalehub.avacore`) را در فهرست موتورهای نصب‌شده جست‌وجو و در صورت وجود انتخاب می‌کند؛ در غیر این صورت موتور پیش‌فرض فعلی Android حفظ می‌شود. این انتخاب در نسخه 0.2.0 اضافه شده و هنوز روی دستگاه واقعی تأیید نشده است.
- بیدارباش «مایکل» در پیش‌زمینه با تشخیص‌گر گفتار Android فعال می‌شود؛ عملکرد پس‌زمینه/صفحه خاموش و تشخیص آکوستیک کاملاً آفلاین تضمین نشده است.
- آزمایشگاه ربات فقط شبیه‌سازی نرم‌افزاری دارد؛ به موتور یا دوربین واقعی متصل نیست.
- عبارت‌های محاوره‌ای و نام‌های جایگزین بیدارباش روی گوشی ذخیره می‌شوند؛ این کار مدل آکوستیک تشخیص گفتار را آموزش نمی‌دهد.

## تنظیمات لازم برای سرویس واسط
در پروژه Vercel متغیر محیطی حساس زیر را فقط در داشبورد Vercel اضافه کنید:
- `GROQ_API_KEY` — کلید API حساب Groq؛ نوع Sensitive/Encrypted و محیط Production (و در صورت نیاز Preview).

اختیاری:
- `GROQ_CHAT_MODEL` — پیش‌فرض `openai/gpt-oss-20b`.

کلید را در GitHub، کد Flutter، فایل‌های برنامه یا پیام چت قرار ندهید. پس از افزودن متغیر، deployment باید دوباره ساخته شود تا توابع آن را دریافت کنند.

## اتصال صدای AvaCore در Android
1. AvaCore را نصب کنید و یک‌بار آزمون صدای فارسی داخل خود برنامه را اجرا کنید.
2. در تنظیمات Android، بخش Text-to-speech output، گزینه Preferred engine را روی AvaCore بگذارید و صدای فارسی را آزمایش کنید.
3. برنامه Michael از Android `TextToSpeech` استاندارد استفاده می‌کند؛ بنابراین از موتور پیش‌فرض انتخاب‌شده (AvaCore) استفاده خواهد کرد. لازم نیست شناسه بسته AvaCore داخل کد ثابت شود.
4. اگر پروژه Android را با Flutter تولید می‌کنید، در `AndroidManifest.xml` برای Android 11+ این query را نیز داخل عنصر اصلی `manifest` قرار دهید تا سرویس‌های TTS قابل مشاهده باشند:

```xml
<queries>
    <intent>
        <action android:name="android.intent.action.TTS_SERVICE" />
    </intent>
</queries>
```

## مجوزهای Android
در `android/app/src/main/AndroidManifest.xml` باید مجوزهای `android.permission.INTERNET` و `android.permission.RECORD_AUDIO` وجود داشته باشند. مجوز میکروفون در زمان اجرا نیز باید از کاربر گرفته شود. این پوشه فعلاً فایل‌های تولیدشده توسط `flutter create` را ندارد؛ بنابراین پیش از build باید پروژه Android با Flutter ایجاد و این مجوزها بررسی شوند.


## بینایی واقعی دوربین — مرحله نخست
- صفحه `MichaelVisionPage` از دوربین گوشی عکس می‌گیرد و با ML Kit تشخیص چهره و دسته‌بندی پایه اشیا را به‌صورت محلی انجام می‌دهد؛ تصویر به سرور ارسال نمی‌شود.
- تشخیص چهره به معنی شناسایی هویت نیست. دسته‌بندی پایه ML Kit جایگزین مدل ۸۰ کلاسه COCO یا مدل اختصاصی موانع نیست؛ توسعه آن مرحله بعدی است.
- مجوز CAMERA در AndroidManifest اضافه شده است. برای پوسته native iOS باید `NSCameraUsageDescription` در Info.plist درج شود.
- این مرحله عکس‌محور است، نه پردازش زنده پیوسته؛ مسیر stream و کالیبراسیون کارایی روی A55 هنوز باید اضافه و آزمایش شود.
