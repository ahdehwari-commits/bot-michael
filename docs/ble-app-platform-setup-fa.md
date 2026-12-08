# تنظیمات BLE در اپلیکیشن مایکل (Android و iOS)

## بسته Flutter
اپلیکیشن از `flutter_blue_plus 2.3.16` برای BLE/GATT و `permission_handler 11.3.1` برای درخواست مجوزهای زمان اجرا استفاده می‌کند. بسته اول فقط BLE را پیاده‌سازی می‌کند و Bluetooth Classic/SPP را پشتیبانی نمی‌کند. استفاده شخصی از flutter_blue_plus رایگان است؛ استفاده تجاری تابع مجوز تجاری ناشر است.

## Android (Samsung A55)
فایل `mobile/android/app/src/main/AndroidManifest.xml` اکنون در شاخه توسعه ایجاد شده و مجوزهای BLE نسخه‌های جدید و قدیمی اندروید را دارد. این فایل باید در ساختار native تولیدشده Flutter قرار بگیرد:

```xml
<uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />

<uses-permission
    android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />

<uses-permission
    android:name="android.permission.BLUETOOTH"
    android:maxSdkVersion="30" />
<uses-permission
    android:name="android.permission.BLUETOOTH_ADMIN"
    android:maxSdkVersion="30" />
<uses-permission
    android:name="android.permission.ACCESS_FINE_LOCATION"
    android:maxSdkVersion="30" />
<uses-permission
    android:name="android.permission.ACCESS_COARSE_LOCATION"
    android:maxSdkVersion="28" />
```

حداقل Android SDK باید 21 باشد. در Android 12 به بعد، کد transport با permission_handler مجوزهای BLUETOOTH_SCAN و BLUETOOTH_CONNECT را درخواست می‌کند. در Android 11 و پایین‌تر، مجوز مکان برای اسکن BLE لازم است و مسیر سازگاری آن هنوز پیاده‌سازی نشده؛ هدف فعلی آزمایش روی Samsung A55 با Android 12 یا بالاتر است. اگر مجوز یا Bluetooth خاموش باشد، اپ باید اتصال را غیرفعال نشان دهد و هیچ فرمان حرکتی ارسال نکند.

## iOS
در `ios/Runner/Info.plist` داخل `dict` اضافه شود:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>برای اتصال BLE و کنترل ایمن ربات مایکل به بلوتوث نیاز است.</string>
```

برای نسخه اول، کنترل ربات فقط در زمانی که اپ در پیش‌زمینه است فعال می‌شود. در پس‌زمینه یا پس از بسته‌شدن اپ، ایمنی به Heartbeat و watchdog مستقل ESP32 وابسته است؛ روی ادامه کار BLE در پس‌زمینه حساب نکنید.

## محدودیت نسخه وب/PWA
ارتباط BLE در نسخه وب به پشتیبانی Web Bluetooth مرورگر وابسته است و در Safari آیفون قابل اتکا/پشتیبانی عمومی نیست. بنابراین کنترل BLE روی آیفون باید از نسخه native iOS (Flutter/CoreBluetooth از طریق همین بسته) انجام شود، نه از PWA داخل Safari. قرارداد GATT و بسته‌های داده در Android و iOS یکسان می‌ماند.

## وضعیت مخزن
- فایل Manifest اندروید در `mobile/android/app/src/main/AndroidManifest.xml` اضافه شده است.
- کد Flutter اتصال BLE و پنل اتصال در `main.dart` و `michael_ble_control_panel.dart` به هم متصل‌اند.
- ساختار کامل native اندروید (فایل‌های Gradle، Gradle Wrapper و منابع launcher) هنوز در مخزن ایجاد نشده است؛ بنابراین صرف وجود Manifest به معنی آماده بودن APK یا قابل Build بودن پروژه نیست. برای تکمیل، باید از ریشه `mobile` فرمان `flutter create --platforms=android .` اجرا و سپس Manifest حاضر حفظ/ادغام شود.
- فایل `ios/Runner/Info.plist` هنوز ایجاد نشده و پیکربندی iOS در این مرحله انجام نشده است.
