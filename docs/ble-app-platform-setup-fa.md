# تنظیمات BLE در اپلیکیشن مایکل (Android و iOS)

## بسته Flutter
اپلیکیشن از `flutter_blue_plus 2.3.16` استفاده می‌کند. این بسته فقط BLE/GATT را پیاده‌سازی می‌کند و Bluetooth Classic/SPP را پشتیبانی نمی‌کند. برای استفاده شخصی رایگان است؛ استفاده تجاری تابع مجوز تجاری ناشر است.

## Android (Samsung A55)
در فایل `android/app/src/main/AndroidManifest.xml` داخل عنصر `manifest` و پیش از `application` اضافه شود:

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

حداقل Android SDK باید 21 باشد. در Android 12 به بعد، مجوزهای BLUETOOTH_SCAN و BLUETOOTH_CONNECT باید در زمان اجرا نیز مدیریت شوند؛ در Android 11 و پایین‌تر، مجوز مکان برای اسکن BLE لازم است. اگر مجوز یا Bluetooth خاموش باشد، اپ باید اتصال را غیرفعال نشان دهد و هیچ فرمان حرکتی ارسال نکند.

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
در شاخه فعلی، فایل‌های native تولیدشده Android و iOS (مانند AndroidManifest.xml و Info.plist) در مخزن موجود نیستند؛ بنابراین این راهنما تنظیمات لازم را ثبت می‌کند و هنوز آن فایل‌ها را ایجاد یا تغییر نداده است. هنگام آماده‌سازی پروژه native باید این تنظیمات در فایل‌های واقعی اعمال شوند.
