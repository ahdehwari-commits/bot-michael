package com.michael.robot.michael_mobile

import android.content.Context
import dalvik.system.DexClassLoader
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Trusted native extensions run with the app's process privileges.
 * Only load DEX files after the Dart package manager has verified the signed
 * development bundle, publisher trust, hashes and host API compatibility.
 */
interface MichaelNativeModule {
    fun onLoad(context: Context, registrar: MichaelNativeModuleRegistrar)
    fun onUnload() {}
}

class MichaelNativeModuleRegistrar internal constructor(
    private val moduleId: String,
    private val register: (String, Set<String>, (Context, String, Any?, MethodChannel.Result) -> Unit) -> Unit
) {
    fun registerMethod(
        methodName: String,
        allowedPluginIds: Set<String> = emptySet(),
        handler: (Context, String, Any?, MethodChannel.Result) -> Unit
    ) {
        require(methodName.startsWith("$moduleId.") && methodName.length <= 160) {
            "Native module methods must be namespaced by module ID."
        }
        require(allowedPluginIds.size <= 32 && allowedPluginIds.all {
            it.matches(Regex("^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$"))
        }) {
            "Native module plugin allowlist is invalid."
        }
        register(methodName, allowedPluginIds.toSet(), handler)
    }
}

class MainActivity : FlutterActivity() {
    private data class LoadedModule(
        val instance: MichaelNativeModule,
        val classLoader: DexClassLoader
    )

    private val channelName = "com.michael.robot.michael/native_modules"
    private data class NativeMethod(
        val allowedPluginIds: Set<String>,
        val handler: (Context, String, Any?, MethodChannel.Result) -> Unit
    )

    private val loadedModules = ConcurrentHashMap<String, LoadedModule>()
    private val nativeMethods = ConcurrentHashMap<String, NativeMethod>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "loadDexModule" -> loadDexModule(call.arguments, result)
                    "unloadDexModule" -> unloadDexModule(call.arguments, result)
                    "nativeModuleStatus" -> result.success(loadedModules.keys.toList())
                    "invokeNativeModule" -> invokeNativeModule(call.arguments, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun loadDexModule(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val moduleId = args?.get("moduleId") as? String
        val version = args?.get("version") as? String
        val dexPath = args?.get("dexPath") as? String
        val entrypoint = args?.get("entrypoint") as? String
        if (moduleId == null || version == null || dexPath == null || entrypoint == null ||
            !moduleId.matches(Regex("^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$")) ||
            !version.matches(Regex("^\\d+\\.\\d+\\.\\d+(?:[-+][0-9A-Za-z.-]+)?$")) ||
            !entrypoint.matches(Regex("^[A-Za-z_$][A-Za-z0-9_$.]*$"))) {
            result.error("INVALID_MODULE", "Native module metadata is invalid.", null)
            return
        }
        if (loadedModules.containsKey(moduleId)) {
            result.error("ALREADY_LOADED", "Native module is already loaded.", null)
            return
        }

        try {
            val moduleRoot = File(filesDir, "app_flutter/michael_native_modules").canonicalFile
            val dexFile = File(dexPath).canonicalFile
            if (!dexFile.path.startsWith(moduleRoot.path + File.separator) ||
                !dexFile.isFile || dexFile.extension != "dex" ||
                dexFile.length() !in 1..(32L * 1024L * 1024L)) {
                result.error("INVALID_DEX_PATH", "DEX must be a bounded file inside app-private module storage.", null)
                return
            }
            // Android 14+ requires dynamically loaded code to be read-only.
            if (!dexFile.setReadOnly() && dexFile.canWrite()) {
                result.error("DEX_NOT_READ_ONLY", "Could not make the DEX file read-only.", null)
                return
            }
            val optimized = File(codeCacheDir, "michael_native_modules/$moduleId/$version")
            if (!optimized.exists() && !optimized.mkdirs()) {
                result.error("MODULE_STORAGE_ERROR", "Could not create optimized module directory.", null)
                return
            }
            val loader = DexClassLoader(
                dexFile.absolutePath,
                optimized.absolutePath,
                null,
                javaClass.classLoader
            )
            val moduleClass = loader.loadClass(entrypoint)
            val instance = moduleClass.getDeclaredConstructor().newInstance() as? MichaelNativeModule
                ?: throw IllegalArgumentException("Entrypoint must implement MichaelNativeModule.")
            val registrar = MichaelNativeModuleRegistrar(moduleId) { methodName, allowedPluginIds, handler ->
                check(!nativeMethods.containsKey(methodName)) { "Native method already registered: $methodName" }
                nativeMethods[methodName] = NativeMethod(allowedPluginIds, handler)
            }
            instance.onLoad(this, registrar)
            loadedModules[moduleId] = LoadedModule(instance, loader)
            result.success(mapOf("moduleId" to moduleId, "version" to version, "loaded" to true))
        } catch (error: Throwable) {
            nativeMethods.keys.removeIf { it.startsWith("$moduleId.") }
            result.error("MODULE_LOAD_FAILED", error.message ?: error.javaClass.simpleName, null)
        }
    }

    private fun invokeNativeModule(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val pluginId = args?.get("pluginId") as? String
        val methodName = args?.get("methodName") as? String
        if (pluginId == null ||
            !pluginId.matches(Regex("^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$")) ||
            methodName == null || methodName.length > 160) {
            result.error("INVALID_NATIVE_CALL", "Native module call metadata is invalid.", null)
            return
        }
        val method = nativeMethods[methodName]
        if (method == null) {
            result.error("UNKNOWN_NATIVE_METHOD", "Native module method is not registered.", null)
            return
        }
        if (!method.allowedPluginIds.contains(pluginId)) {
            result.error("NATIVE_CALL_DENIED", "This plugin is not authorized by the native module.", null)
            return
        }
        try {
            method.handler(this, pluginId, args["arguments"], result)
        } catch (error: Throwable) {
            result.error("NATIVE_MODULE_ERROR", error.message, null)
        }
    }

    private fun unloadDexModule(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val moduleId = args?.get("moduleId") as? String
        if (moduleId == null || !moduleId.matches(Regex("^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$"))) {
            result.error("INVALID_MODULE", "Native module ID is invalid.", null)
            return
        }
        val loaded = loadedModules.remove(moduleId)
        if (loaded == null) {
            result.success(false)
            return
        }
        nativeMethods.keys.removeIf { it.startsWith("$moduleId.") }
        try {
            loaded.instance.onUnload()
            result.success(true)
        } catch (error: Throwable) {
            result.error("MODULE_UNLOAD_FAILED", error.message, null)
        }
        // A DEX class loader cannot be reliably unloaded while references remain.
        // Process restart is the definitive clean unload boundary.
    }
}
