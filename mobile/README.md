# Michael Mobile — نسخه یکپارچه توسعه

این شاخه توسعه مستقل، مغز نرم‌افزاری مایکل را از ماژول سخت‌افزار جدا نگه می‌دارد.

## قابلیت‌های موجود در کد
- مکالمه فارسی با Groq و fallback به Gemini از مسیر API سرور.
- تبدیل گفتار ضبط‌شده به متن فارسی با Groq Whisper.
- پاسخ صوتی با موتورهای محلی Android و دانلود صداهای فارسی Ganji و Amir؛ مسیر fallback ابری نیز وجود دارد.
- مکالمه پیوسته در پیش‌زمینه Android با عبارت بیدارباش «مایکل».
- حافظه بلندمدت Supabase از طریق Edge Function موجود؛ کلید مالک در secure storage اندروید نگهداری می‌شود.
- پنل BLE/GATT، heartbeat، telemetry، توقف و دروازه ایمنی.
- آزمایشگاه نرم‌افزاری فرمان‌های فارسی.
- صفحه جدید بینایی گوشی: پیش‌نمایش دوربین و تحلیل عکس با تشخیص چهره و دسته‌بندی پایه اشیا به‌صورت محلی.

## بینایی
صفحه جدید از دوربین گوشی عکس می‌گیرد و ML Kit را برای تشخیص چهره و دسته‌بندی پایه اشیا اجرا می‌کند. تصویر به سرور ارسال نمی‌شود. تشخیص چهره به معنی شناسایی هویت نیست. مدل پایه اشیا جایگزین مدل کامل COCO برای تشخیص شخص تمام‌قد، صندلی، بطری و موانع نیست. پردازش زنده پیوسته، tracking، مدل آفلاین کامل و فاصله‌سنجی کالیبره‌شده مراحل بعدی‌اند.

## صوت همیشه آماده
حالت موجود، آماده‌باش در زمان باز بودن برنامه و فعال بودن آن در پیش‌زمینه است. Android ممکن است سرویس تشخیص گفتار را متوقف کند؛ این نسخه هنوز شنود تضمین‌شده در پس‌زمینه یا صفحه خاموش و wake-word آکوستیک کاملاً آفلاین ندارد. مرحله بعد، مدل wake-word محلی و foreground service قابل‌کنترل است.

## سخت‌افزار و ایمنی
- ارتباط کنترلی فقط BLE/GATT است؛ Bluetooth Classic و SPP برای این پروتکل استفاده نمی‌شوند.
- Samsung A55 مغز هوشمند، مکالمه، حافظه، دوربین و بینایی است؛ ESP32 کنترلر BLE و ایمنی موتورهاست.
- Firmware فعلی ESP32 برای آزمون BLE بدون حرکت طراحی شده است.
- در اپ و Firmware، نگاشت پایه‌ها و خروجی موتورها قفل هستند. فرمان DRIVE و ARM تا تأیید برد، پایه‌ها، درایور، جریان موتورها، تغذیه و تست ایمنی اجرا نمی‌شود.
- قطع BLE یا heartbeat باید در Firmware به STOP منجر شود. STOP نرم‌افزاری جایگزین کلید قطع برق فیزیکی نیست.

## اجرای محلی
از پوشه mobile:

    flutter pub get
    flutter test
    flutter run

ساخت APK آزمایشی ARM64:

    flutter build apk --debug --target-platform android-arm64 --split-per-abi

## افزونه‌ها و iOS
- قرارداد Manifest اکنون شناسه ناشر و keyId را اجباری می‌کند؛ نصب‌کننده موبایل همچنان verifier امضا را از میزبان دریافت می‌کند و Trust Store واقعی Ed25519 هنوز تکمیل نشده است.
- برای iOS، کلاس Dart به نام MichaelIosCapabilityAdapter و منبع Swift در mobile/ios_host آماده شده‌اند؛ اما مخزن هنوز پروژه Flutter ios/Runner ندارد و این Swift به AppDelegate متصل یا در Xcode کامپایل نشده است.
- برای ساخت میزبان iOS باید ابتدا پروژه Runner با Flutter تولید شود، پل Swift به FlutterMethodChannel ثبت شود و Info.plist با توضیحات حریم خصوصی تکمیل گردد.
- Safari آیفون برای Web Bluetooth مناسب نیست؛ اتصال BLE ربات باید از CoreBluetooth در میزبان بومی iOS انجام شود.
- Bridge فعلی فقط وضعیت قابلیت و درخواست مجوز را مدیریت می‌کند؛ سرویس‌های واقعی stream دوربین/میکروفون، داده حسگر و اتصال BLE هنوز باید پشت Host API پیاده‌سازی شوند.

## مجوزها
Android نیازمند CAMERA، RECORD_AUDIO، INTERNET و مجوزهای BLE است. برای پوسته native iOS باید کلیدهای NSCameraUsageDescription، NSMicrophoneUsageDescription، NSLocationWhenInUseUsageDescription و NSBluetoothAlwaysUsageDescription در Info.plist تنظیم شوند. در صورت استفاده از Face ID، NSFaceIDUsageDescription نیز لازم است.

## کلیدهای سرور
مبنای API موبایل: https://bot-michael-ecru.vercel.app ؛ مسیرهای chat، transcribe و speech روی همین دامنه Production موجودند و هر سه فقط POST می‌پذیرند. کلیدهای Groq و Gemini برای این پروژه در Vercel Environment Variables با نوع Sensitive/Encrypted نگهداری می‌شوند. کلیدها فقط در Vercel Environment Variables با نوع Sensitive/Encrypted نگهداری شوند. هیچ کلید API یا کلید مالک Supabase نباید داخل کد موبایل یا مخزن قرار گیرد.

معیارهای تکمیل و آزمون در سند معماری یکپارچه ثبت شده‌اند.