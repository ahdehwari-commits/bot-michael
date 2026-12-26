package com.michael.robot.michael_mobile

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.provider.OpenableColumns
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "michael/update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "version" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong())
                    }
                    "supportedAbi" -> {
                        val abi = android.os.Build.SUPPORTED_ABIS.firstOrNull {
                            it == "arm64-v8a" || it == "armeabi-v7a"
                        }
                        requireNotNull(abi) { "Unsupported Android CPU architecture" }
                        result.success(abi)
                    }
                    "installedApkPath" -> {
                        val source = File(packageManager.getApplicationInfo(packageName, 0).sourceDir)
                        require(source.isFile && source.length() > 0) { "Installed base APK unavailable" }
                        // Read the installed base APK directly: do not duplicate a 200+ MB file in cache.
                        result.success(source.absolutePath)
                    }
                    "stageUpdate" -> {
                        val sourcePath = call.argument<String>("path")
                            ?: error("Staged APK path missing")
                        val source = File(sourcePath)
                        require(source.isFile && source.length() > 0) { "Staged APK missing" }
                        val staging = File(cacheDir, "michael-staging").canonicalFile
                        require(source.canonicalFile.parentFile == staging) { "Staged APK path is outside the updater cache" }
                        val target = File(cacheDir, "michael-update.apk")
                        if (target.exists()) require(target.delete()) { "Could not remove previous staged APK" }
                        // Both paths are inside this app's cache directory; rename avoids
                        // creating a second full-size APK and temporarily doubling storage.
                        require(source.renameTo(target)) { "Could not atomically stage update APK" }
                        require(target.isFile && target.length() > 0) { "Staged APK move incomplete" }
                        result.success(true)
                    }
                    "install" -> {
                        val file = File(cacheDir, "michael-update.apk")
                        require(file.isFile && file.length() > 0) { "Update file missing" }
                        val flags = if (android.os.Build.VERSION.SDK_INT >= 28)
                            PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                        val archive = packageManager.getPackageArchiveInfo(file.absolutePath, flags)
                            ?: error("Invalid APK")
                        val current = packageManager.getPackageInfo(packageName, flags)
                        require(archive.packageName == packageName) { "Package mismatch" }
                        val av = if (android.os.Build.VERSION.SDK_INT >= 28) archive.longVersionCode else archive.versionCode.toLong()
                        val cv = if (android.os.Build.VERSION.SDK_INT >= 28) current.longVersionCode else current.versionCode.toLong()
                        require(av > cv) { "Version is not newer" }
                        val expected = call.argument<Number>("versionCode")?.toLong()
                        require(expected != null && av == expected) { "Version mismatch" }
                        val a = if (android.os.Build.VERSION.SDK_INT >= 28) {
                            archive.signingInfo?.apkContentsSigners?.map { it.toCharsString() }?.toSet()
                        } else {
                            @Suppress("DEPRECATION")
                            archive.signatures?.map { it.toCharsString() }?.toSet()
                        }
                        val b = if (android.os.Build.VERSION.SDK_INT >= 28) {
                            current.signingInfo?.apkContentsSigners?.map { it.toCharsString() }?.toSet()
                        } else {
                            @Suppress("DEPRECATION")
                            current.signatures?.map { it.toCharsString() }?.toSet()
                        }
                        require(!a.isNullOrEmpty() && a == b) { "Signing certificate mismatch" }
                        if (!packageManager.canRequestPackageInstalls()) {
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success("permission")
                        } else {
                            val uri = Uri.parse("content://$packageName.michaelupdate/apk")
                            val intent = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(intent)
                            result.success("installer")
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("UPDATE", e.message, null) }
        }
    }
}

class MichaelUpdateProvider : ContentProvider() {
    override fun onCreate() = true
    private fun file(uri: Uri): File {
        require(uri.path == "/apk") { "Invalid URI" }
        return File(requireNotNull(context).cacheDir, "michael-update.apk")
    }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        require(mode == "r")
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }
    override fun getType(uri: Uri) = "application/vnd.android.package-archive"
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        val target = file(uri)
        val columns = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val cursor = MatrixCursor(columns, 1)
        val row = Array<Any?>(columns.size) { index ->
            when (columns[index]) {
                OpenableColumns.DISPLAY_NAME -> "michael-update.apk"
                OpenableColumns.SIZE -> target.length()
                else -> null
            }
        }
        cursor.addRow(row)
        return cursor
    }
    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
}
