package com.michael.robot.michael_mobile

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val METHOD_CHANNEL = "com.michael.robot/wake_service"
        const val EVENT_CHANNEL = "com.michael.robot/wake_events"
        const val ACTION_WAKE_EVENT = "com.michael.robot.michael_mobile.WAKE_EVENT"
    }

    private var eventSink: EventChannel.EventSink? = null
    private var receiverRegistered = false

    private val wakeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != ACTION_WAKE_EVENT) return
            val type = intent.getStringExtra("type") ?: return
            val payload = when (type) {
                "result" -> mapOf(
                    "type" to "result",
                    "words" to (intent.getStringExtra("words") ?: ""),
                    "isFinal" to intent.getBooleanExtra("isFinal", false)
                )
                "error" -> mapOf(
                    "type" to "error",
                    "message" to (intent.getStringExtra("message") ?: "خطای تشخیص گفتار")
                )
                else -> mapOf(
                    "type" to "status",
                    "status" to (intent.getStringExtra("status") ?: type)
                )
            }
            runOnUiThread { eventSink?.success(payload) }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(SpeechRecognizer.isRecognitionAvailable(this))
                    "start" -> {
                        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                            result.error("MIC_PERMISSION", "اجازه میکروفون داده نشده است", null)
                        } else {
                            try {
                                val serviceIntent = Intent(this, MichaelWakeForegroundService::class.java)
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    startForegroundService(serviceIntent)
                                } else {
                                    startService(serviceIntent)
                                }
                                result.success(true)
                            } catch (error: Exception) {
                                result.error("WAKE_START_FAILED", error.message, null)
                            }
                        }
                    }
                    "stop" -> {
                        stopService(Intent(this, MichaelWakeForegroundService::class.java))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        if (!receiverRegistered) {
            val filter = IntentFilter(ACTION_WAKE_EVENT)
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(wakeReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(wakeReceiver, filter)
            }
            receiverRegistered = true
        }
    }

    override fun onDestroy() {
        if (receiverRegistered) {
            unregisterReceiver(wakeReceiver)
            receiverRegistered = false
        }
        eventSink = null
        super.onDestroy()
    }
}
