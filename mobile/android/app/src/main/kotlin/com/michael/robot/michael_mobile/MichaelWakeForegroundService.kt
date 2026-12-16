package com.michael.robot.michael_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.content.pm.ServiceInfo

class MichaelWakeForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "michael_wake_channel"
        private const val NOTIFICATION_ID = 7301
        private const val ACTION_EVENT = MainActivity.ACTION_WAKE_EVENT
    }

    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var running = false
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "com.michael.robot.STOP_WAKE") {
            sendEvent("status", status = "userStopped")
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        startWakeForeground()
        acquireWakeLock()
        startRecognition()
        return START_STICKY
    }

    private fun startWakeForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "بیدارباش صوتی مایکل",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "اعلان دائمی هنگام فعال بودن شنود واژه بیدارباش مایکل"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this,
            7301,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stopService = PendingIntent.getService(
            this,
            7302,
            Intent(this, MichaelWakeForegroundService::class.java).apply {
                action = "com.michael.robot.STOP_WAKE"
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("بیدارباش مایکل فعال است")
            .setContentText("میکروفون منتظر شنیدن «مایکل» است؛ برای توقف از دکمه توقف استفاده کن.")
            .setContentIntent(openApp)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(android.R.drawable.ic_media_pause, "توقف شنود", stopService)
            .build()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "$packageName:MichaelWakeWord"
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun startRecognition() {
        if (!running) return
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            sendEvent("error", message = "سرویس تشخیص گفتار اندروید در دسترس نیست.")
            stopSelf()
            return
        }
        try {
            recognizer?.destroy()
            recognizer = SpeechRecognizer.createSpeechRecognizer(this).apply {
                setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {
                        sendEvent("status", status = "ready")
                    }
                    override fun onBeginningOfSpeech() {
                        sendEvent("status", status = "listening")
                    }
                    override fun onRmsChanged(rmsdB: Float) {}
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onError(error: Int) {
                        sendEvent("error", message = "کد خطای تشخیص گفتار اندروید: $error؛ تلاش مجدد انجام می‌شود.")
                        scheduleRestart()
                    }
                    override fun onResults(results: Bundle?) {
                        emitResults(results, true)
                        scheduleRestart()
                    }
                    override fun onPartialResults(partialResults: Bundle?) {
                        emitResults(partialResults, false)
                    }
                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })
            }
            val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "fa-IR")
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "fa-IR")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
            }
            recognizer?.startListening(request)
            sendEvent("status", status = "listening")
        } catch (error: Exception) {
            sendEvent("error", message = error.message ?: "شروع تشخیص گفتار ناموفق بود")
            scheduleRestart()
        }
    }

    private fun emitResults(bundle: Bundle?, isFinal: Boolean) {
        val words = bundle
            ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.firstOrNull()
            .orEmpty()
        if (words.isNotBlank()) {
            sendEvent("result", words = words, isFinal = isFinal)
        }
    }

    private fun scheduleRestart() {
        if (!running) return
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({
            if (running) startRecognition()
        }, 650)
    }

    private fun sendEvent(
        type: String,
        words: String = "",
        isFinal: Boolean = false,
        status: String = "",
        message: String = ""
    ) {
        sendBroadcast(
            Intent(ACTION_EVENT).setPackage(packageName).apply {
                putExtra("type", type)
                putExtra("words", words)
                putExtra("isFinal", isFinal)
                putExtra("status", status)
                putExtra("message", message)
            }
        )
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacksAndMessages(null)
        try {
            recognizer?.cancel()
            recognizer?.destroy()
        } catch (_: Exception) {}
        recognizer = null
        if (wakeLock?.isHeld == true) wakeLock?.release()
        wakeLock = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        sendEvent("status", status = "done")
        super.onDestroy()
    }
}
