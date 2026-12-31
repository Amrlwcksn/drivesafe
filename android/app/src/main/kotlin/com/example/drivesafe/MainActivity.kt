package com.example.drivesafe

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "drivesafe/audio"
    private val pickVoicePackRequestCode = 4202
    private val saveVoicePackRequestCode = 4203
    private val maxVoicePackBytes = 50L * 1024L * 1024L
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var gaplessPlayer: GaplessClipPlayer? = null
    private var clipResult: MethodChannel.Result? = null
    private var methodChannel: MethodChannel? = null
    private var audioManager: AudioManager? = null
    private var audioDeviceCallback: AudioDeviceCallback? = null
    private var audioMonitoringStarted = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private val notifyDevicesRunnable = Runnable {
        val manager = audioManager ?: return@Runnable
        try {
            methodChannel?.invokeMethod(
                "audioDevicesChanged",
                externalOutputDevices(manager)
            )
        } catch (_: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        )
        methodChannel = channel
        if (gaplessPlayer == null) {
            gaplessPlayer = GaplessClipPlayer(applicationContext)
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "playClip" -> playClip(call.arguments, result)
                "playClips" -> playClips(call.arguments, result)
                "setVoiceVolume" -> {
                    val rawVol = (call.arguments as? Map<*, *>)?.get("volume") as? Number
                    if (rawVol != null) {
                        gaplessPlayer?.setVolume(rawVol.toFloat())
                    }
                    result.success(true)
                }
                "stopClip" -> {
                    finishClip(false)
                    result.success(true)
                }
                "pickVoicePack" -> pickVoicePack(result)
                "saveVoicePack" -> saveDocument(
                    call.arguments,
                    defaultName = "template-drivesafe.dsvoice",
                    defaultMime = "application/octet-stream",
                    result = result
                )
                "saveFile" -> saveDocument(
                    call.arguments,
                    defaultName = "drivesafe-export.json",
                    defaultMime = "application/json",
                    result = result
                )
                "saveToDownloads" -> saveToDownloads(call.arguments, result)
                "startAudioDeviceMonitoring" -> startAudioDeviceMonitoring(result)
                "startForegroundService" -> {
                    try {
                        val intent = Intent(this, DriveSafeService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "stopForegroundService" -> {
                    try {
                        stopService(Intent(this, DriveSafeService::class.java))
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startAudioDeviceMonitoring(result: MethodChannel.Result) {
        val manager = getSystemService(AudioManager::class.java)
        if (manager == null) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        if (!audioMonitoringStarted) {
            val callback = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    notifyAudioDevicesChanged()
                }

                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                    notifyAudioDevicesChanged()
                }
            }
            try {
                manager.registerAudioDeviceCallback(
                    callback,
                    Handler(Looper.getMainLooper())
                )
                audioManager = manager
                audioDeviceCallback = callback
                audioMonitoringStarted = true
            } catch (_: Exception) {
                result.success(emptyList<Map<String, Any>>())
                return
            }
        }
        result.success(externalOutputDevices(manager))
    }

    private fun externalOutputDevices(manager: AudioManager): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        val devices = try {
            manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        } catch (_: Exception) {
            return result
        }
        for (device in devices) {
            if (!isExternalAudioDevice(device)) continue
            val info = hashMapOf<String, Any>(
                "id" to device.id,
                "type" to device.type
            )
            val name = try {
                device.productName?.toString()
            } catch (_: Exception) {
                null
            }
            if (!name.isNullOrBlank()) info["name"] = name
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val address = try {
                    device.address
                } catch (_: Exception) {
                    null
                }
                if (!address.isNullOrBlank()) info["address"] = address
            }
            result.add(info)
        }
        return result
    }

    private fun isExternalAudioDevice(device: AudioDeviceInfo): Boolean {
        return when (device.type) {
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_LINE_DIGITAL -> true
            else -> Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && (
                device.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    device.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
                )
        }
    }

    private fun notifyAudioDevicesChanged() {
        if (audioManager == null) return
        mainHandler.removeCallbacks(notifyDevicesRunnable)
        mainHandler.postDelayed(notifyDevicesRunnable, 400L)
    }

    private fun pickVoicePack(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("busy", "Pemilih file sedang terbuka.", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("application/zip", "application/octet-stream")
                )
            }
            pendingPickResult = result
            startActivityForResult(intent, pickVoicePackRequestCode)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("picker_unavailable", e.message, null)
        }
    }

    private fun saveDocument(
        arguments: Any?,
        defaultName: String,
        defaultMime: String,
        result: MethodChannel.Result
    ) {
        if (pendingSaveResult != null) {
            result.error("busy", "Dialog simpan sedang terbuka.", null)
            return
        }
        val args = arguments as? Map<*, *>
        val bytes = args?.get("bytes") as? ByteArray
        val rawName = args?.get("fileName") as? String
        val rawMime = args?.get("mimeType") as? String
        val fileName = if (rawName.isNullOrBlank()) defaultName else rawName
        val mimeType = if (rawMime.isNullOrBlank()) defaultMime else rawMime
        if (bytes == null || bytes.isEmpty()) {
            result.error("invalid", "Data file yang akan disimpan kosong.", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mimeType
                putExtra(Intent.EXTRA_TITLE, fileName)
            }
            pendingSaveResult = result
            pendingSaveBytes = bytes
            startActivityForResult(intent, saveVoicePackRequestCode)
        } catch (e: Exception) {
            pendingSaveResult = null
            pendingSaveBytes = null
            result.error("picker_unavailable", e.message, null)
        }
    }

    private fun saveToDownloads(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val bytes = args?.get("bytes") as? ByteArray
        val rawName = args?.get("fileName") as? String
        val rawMime = args?.get("mimeType") as? String
        val rawSubdir = args?.get("subDir") as? String
        val fileName = if (rawName.isNullOrBlank()) "drivesafe-export.json" else rawName
        val mimeType = if (rawMime.isNullOrBlank()) "application/json" else rawMime
        val subDir = if (rawSubdir.isNullOrBlank()) "drivesave" else rawSubdir
        if (bytes == null || bytes.isEmpty()) {
            result.error("invalid", "Data file yang akan disimpan kosong.", null)
            return
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/$subDir"
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    values
                )
                if (uri == null) {
                    result.error("write_failed", "Gagal membuat file di $relativePath.", null)
                    return
                }
                try {
                    val stream = contentResolver.openOutputStream(uri)
                    if (stream == null) {
                        contentResolver.delete(uri, null, null)
                        result.error("write_failed", "Tidak dapat membuka tujuan penyimpanan.", null)
                        return
                    }
                    stream.use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    val doneValues = ContentValues().apply {
                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                    }
                    contentResolver.update(uri, doneValues, null, null)
                    result.success("Download/$subDir/$fileName")
                } catch (e: Exception) {
                    contentResolver.delete(uri, null, null)
                    result.error("write_failed", e.message, null)
                }
                return
            }

            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS
            )
            val targetDir = File(downloadsDir, subDir)
            if (!targetDir.exists() && !targetDir.mkdirs()) {
                result.error("write_failed", "Gagal membuat folder Download/$subDir.", null)
                return
            }
            val outFile = File(targetDir, fileName)
            outFile.outputStream().use { out ->
                out.write(bytes)
                out.flush()
            }
            result.success("Download/$subDir/$fileName")
        } catch (e: Exception) {
            result.error("write_failed", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickVoicePackRequestCode) {
            super.onActivityResult(requestCode, resultCode, data)
            val result = pendingPickResult ?: return
            pendingPickResult = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(null)
                return
            }
            val output = File(
                cacheDir,
                "voicepack_import_${System.currentTimeMillis()}.dsvoice"
            )
            try {
                val input = contentResolver.openInputStream(uri)
                if (input == null) {
                    result.error("read_failed", "Tidak dapat membaca file paket.", null)
                    return
                }
                input.use { source ->
                    output.outputStream().use { target -> source.copyTo(target) }
                }
                if (output.length() > maxVoicePackBytes) {
                    output.delete()
                    result.error(
                        "too_large",
                        "Ukuran paket melebihi batas 50 MB.",
                        null
                    )
                    return
                }
                result.success(output.absolutePath)
            } catch (e: Exception) {
                output.delete()
                result.error("read_failed", e.message, null)
            }
            return
        }
        if (requestCode == saveVoicePackRequestCode) {
            super.onActivityResult(requestCode, resultCode, data)
            val result = pendingSaveResult ?: return
            val bytes = pendingSaveBytes
            pendingSaveResult = null
            pendingSaveBytes = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
                result.success(false)
                return
            }
            try {
                val output = contentResolver.openOutputStream(uri)
                if (output == null) {
                    result.error(
                        "write_failed",
                        "Tidak dapat membuka tujuan penyimpanan.",
                        null
                    )
                    return
                }
                output.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                }
                result.success(true)
            } catch (e: Exception) {
                result.error("write_failed", e.message, null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun playClip(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val path = args?.get("path") as? String
        val volume = (args?.get("volume") as? Number)?.toFloat()
        if (path.isNullOrBlank()) {
            result.success(false)
            return
        }
        playClipsInternal(listOf(path), volume, result)
    }

    private fun playClips(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val rawPaths = args?.get("paths") as? List<*>
        val volume = (args?.get("volume") as? Number)?.toFloat()
        val paths = rawPaths?.mapNotNull { (it as? String)?.takeIf { p -> p.isNotBlank() } }
            ?: emptyList()
        if (paths.isEmpty()) {
            result.success(false)
            return
        }
        playClipsInternal(paths, volume, result)
    }

    private fun playClipsInternal(
        paths: List<String>,
        volume: Float?,
        result: MethodChannel.Result
    ) {
        finishClip(false)
        val player = gaplessPlayer ?: GaplessClipPlayer(applicationContext).also {
            gaplessPlayer = it
        }
        clipResult = result
        player.play(paths, volume) { completed ->
            val pending = clipResult
            if (pending === result) {
                clipResult = null
                try {
                    pending.success(completed)
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun finishClip(success: Boolean) {
        val pending = clipResult
        clipResult = null
        gaplessPlayer?.stop()
        try {
            pending?.success(success)
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        finishClip(false)
        mainHandler.removeCallbacks(notifyDevicesRunnable)
        gaplessPlayer?.dispose()
        gaplessPlayer = null
        audioDeviceCallback?.let { callback ->
            try {
                audioManager?.unregisterAudioDeviceCallback(callback)
            } catch (_: Exception) {
            }
        }
        audioDeviceCallback = null
        audioManager = null
        audioMonitoringStarted = false
        methodChannel = null
        pendingPickResult?.success(null)
        pendingPickResult = null
        pendingSaveResult?.success(false)
        pendingSaveResult = null
        pendingSaveBytes = null
        super.onDestroy()
    }
}
