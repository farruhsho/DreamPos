package uz.dreamdev.dreampos

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.media.AudioManager
import android.media.ExifInterface
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import java.util.zip.ZipFile

/**
 * DreamPOS device channel `uz.dreamdev.dreampos/device` (Dart side:
 * lib/core/hardware/camera/device_channel.dart). App code, not a package
 * (docs/MOBILE.md).
 *
 * - `beep`: short confirmation tone after an accepted camera scan.
 * - `beepLow`: short low tone; twice = a refused barcode scan (PICKER_SPEC §7.5 п. 4).
 * - `openAppSettings`: the app's system settings page (camera permission
 *   denied permanently).
 * - `takePhoto`: the system camera app (ACTION_IMAGE_CAPTURE) writes the
 *   invoice photo into cache/invoices/ through the FileProvider. The target
 *   is noted in cache/invoices/pending.json first, so a photo survives the
 *   app process being killed while the camera app is open (`pendingPhoto`).
 * - `prepareImage`: EXIF + manual rotation, downscale to 3200 px on the long
 *   side (≈275 DPI for A4), grayscale, PNG; for Tesseract (Leptonica ignores
 *   EXIF).
 * - `copyTessdata`: copies assets/tessdata/<lang>.traineddata to
 *   files/tessdata/ (size check) and returns the files dir (tesseract_ocr
 *   wants the parent of `tessdata/`).
 * - In-app update (platform-plus R2, lib/modules/m22_data/application/updater.dart):
 *   `canInstallPackages`, `openInstallSettings` (the system page «Install
 *   unknown apps» of DreamPOS), `extractZipEntry` (one file out of the
 *   downloaded zip, java.util.zip, into cache/updates/ only) and
 *   `installApk` (the system package installer through the FileProvider;
 *   cache/updates/ only). Android itself refuses an APK signed with another
 *   key, so the app data is never replaced by a foreign build.
 * - Store profiles (platform-plus R5b, lib/core/db/store_profiles.dart):
 *   `restartApp` starts the launcher activity in a new task and ends this
 *   process, so the next start opens the store chosen in profiles.json (the
 *   database is closed on the Dart side first).
 */
class MainActivity : FlutterActivity() {
    private var tone: ToneGenerator? = null
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var photoResult: MethodChannel.Result? = null
    private var photoFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "beep" -> {
                        beep()
                        result.success(null)
                    }
                    "beepLow" -> {
                        beep(ToneGenerator.TONE_PROP_NACK, 140)
                        result.success(null)
                    }
                    "openAppSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        result.success(
                            try {
                                startActivity(intent)
                                true
                            } catch (e: Exception) {
                                false
                            },
                        )
                    }
                    "takePhoto" -> takePhoto(result)
                    "pendingPhoto" -> result.success(pendingPhoto())
                    "clearPendingPhoto" -> {
                        pendingFile().delete()
                        result.success(null)
                    }
                    "prepareImage" -> {
                        val path = call.argument<String>("path")
                        val rotate = call.argument<Int>("rotate") ?: 0
                        if (path == null) {
                            result.error("INVALID_ARGUMENT", "path", null)
                        } else {
                            background(result) { prepareImage(path, rotate) }
                        }
                    }
                    "copyTessdata" -> background(result) { copyTessdata() }
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "openInstallSettings" -> result.success(openInstallSettings())
                    "extractZipEntry" -> {
                        val zip = call.argument<String>("zip")
                        val entry = call.argument<String>("entry")
                        val dest = call.argument<String>("dest")
                        if (zip == null || entry == null || dest == null) {
                            result.error("INVALID_ARGUMENT", "zip, entry, dest", null)
                        } else {
                            background(result) { extractZipEntry(zip, entry, dest) }
                        }
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("INVALID_ARGUMENT", "path", null)
                        } else {
                            result.success(installApk(path))
                        }
                    }
                    "restartApp" -> {
                        val launch = packageManager.getLaunchIntentForPackage(packageName)
                        if (launch?.component == null) {
                            result.success(false)
                        } else {
                            result.success(true)
                            main.postDelayed({ restartApp(launch) }, 300)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ------------------------------------------------------- restart (R5b)

    private fun restartApp(launch: Intent) {
        startActivity(Intent.makeRestartActivityTask(launch.component))
        Runtime.getRuntime().exit(0)
    }

    // ------------------------------------------------------------ photo

    private fun invoicesDir(): File = File(cacheDir, "invoices").also { it.mkdirs() }

    private fun pendingFile(): File = File(invoicesDir(), "pending.json")

    private fun takePhoto(result: MethodChannel.Result) {
        if (photoResult != null) {
            result.error("BUSY", "A photo is already being taken", null)
            return
        }
        photoResult = result
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA)
            return
        }
        launchCamera()
    }

    private fun launchCamera() {
        val result = photoResult ?: return
        try {
            val file = File(invoicesDir(), "photo_${System.currentTimeMillis()}.jpg")
            pendingFile().writeText("{\"path\":\"${file.absolutePath.replace("\\", "\\\\").replace("\"", "\\\"")}\"}")
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            photoFile = file
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PHOTO)
        } catch (e: Exception) {
            photoResult = null
            photoFile = null
            pendingFile().delete()
            result.error("NO_CAMERA_APP", e.message, null)
        }
    }

    @Deprecated("Activity API used by FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PHOTO) return
        val result = photoResult ?: return
        val file = photoFile
        photoResult = null
        photoFile = null
        pendingFile().delete()
        if (resultCode == Activity.RESULT_OK && file != null && file.length() > 0) {
            result.success(file.absolutePath)
        } else {
            file?.delete()
            result.success(null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_CAMERA) return
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            launchCamera()
        } else {
            val result = photoResult
            photoResult = null
            result?.error("CAMERA_DENIED", "Camera permission denied", null)
        }
    }

    /** The photo of a capture the app did not see finish (process death). */
    private fun pendingPhoto(): String? {
        val p = pendingFile()
        if (!p.exists() || photoResult != null) return null
        val path = Regex("\"path\":\"(.*)\"").find(p.readText())?.groupValues?.get(1)
            ?.replace("\\\"", "\"")?.replace("\\\\", "\\")
        val f = path?.let { File(it) }
        if (f == null || !f.exists() || f.length() == 0L) {
            p.delete()
            f?.delete()
            return null
        }
        return f.absolutePath
    }

    // ------------------------------------------------------------ prepare

    private fun prepareImage(path: String, rotate: Int): String {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalArgumentException("Not an image: $path")
        val long = maxOf(bounds.outWidth, bounds.outHeight)
        var sample = 1
        while (long / (sample * 2) >= TARGET_LONG_SIDE) sample *= 2
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val src = BitmapFactory.decodeFile(path, opts) ?: throw IllegalArgumentException("Cannot decode $path")
        val exif = try {
            when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                else -> 0
            }
        } catch (e: Exception) {
            0
        }
        val degrees = ((exif + rotate) % 360 + 360) % 360
        val srcLong = maxOf(src.width, src.height)
        val scale = if (srcLong > TARGET_LONG_SIDE) TARGET_LONG_SIDE.toFloat() / srcLong else 1f
        val m = Matrix().apply {
            postScale(scale, scale)
            postRotate(degrees.toFloat())
        }
        val turned = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
        if (turned !== src) src.recycle()
        val out = Bitmap.createBitmap(turned.width, turned.height, Bitmap.Config.RGB_565)
        val paint = Paint().apply {
            colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0f) })
        }
        Canvas(out).drawBitmap(turned, 0f, 0f, paint)
        turned.recycle()
        val dest = File(invoicesDir(), "prep_${System.currentTimeMillis()}.png")
        FileOutputStream(dest).use { out.compress(Bitmap.CompressFormat.PNG, 100, it) }
        out.recycle()
        return dest.absolutePath
    }

    // ------------------------------------------------------------ tessdata

    private fun copyTessdata(): String {
        val dir = File(filesDir, "tessdata").also { it.mkdirs() }
        val names = assets.list("tessdata")?.filter { it.endsWith(".traineddata") } ?: emptyList()
        for (name in names) {
            val asset = "tessdata/$name"
            val size = try {
                assets.openFd(asset).use { it.length }
            } catch (e: Exception) {
                -1L
            }
            val dest = File(dir, name)
            if (dest.exists() && size > 0 && dest.length() == size) continue
            val tmp = File(dir, "$name.tmp")
            assets.open(asset).use { input -> FileOutputStream(tmp).use { input.copyTo(it) } }
            if (!tmp.renameTo(dest)) {
                dest.delete()
                tmp.renameTo(dest)
            }
        }
        return filesDir.absolutePath
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val v = work()
                main.post { result.success(v) }
            } catch (e: Throwable) {
                main.post { result.error("FAILED", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ------------------------------------------------------------ update

    private fun updatesDir(): File = File(cacheDir, "updates").also { it.mkdirs() }

    /** [file] lies inside cache/updates/ (no `..`, no symlink tricks). */
    private fun insideUpdates(file: File): Boolean {
        val root = updatesDir().canonicalPath + File.separator
        return file.canonicalPath.startsWith(root)
    }

    private fun canInstallPackages(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) packageManager.canRequestPackageInstalls() else true

    private fun openInstallSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Copies the file named [entry] (any folder of the zip) to [dest]; null when absent. */
    private fun extractZipEntry(zip: String, entry: String, dest: String): String? {
        if (entry.isEmpty() || entry.contains('/') || entry.contains('\\') || entry.contains("..")) {
            throw IllegalArgumentException("entry")
        }
        val src = File(zip)
        val out = File(dest)
        if (!insideUpdates(src) || !insideUpdates(out)) throw IllegalArgumentException("path")
        ZipFile(src).use { z ->
            val e = z.entries().asSequence().firstOrNull { !it.isDirectory && it.name.substringAfterLast('/') == entry }
                ?: return null
            out.parentFile?.mkdirs()
            val tmp = File(out.path + ".part")
            z.getInputStream(e).use { input -> FileOutputStream(tmp).use { input.copyTo(it) } }
            out.delete()
            if (!tmp.renameTo(out)) throw IllegalStateException("rename")
            return out.absolutePath
        }
    }

    private fun installApk(path: String): Boolean {
        val file = File(path)
        if (!file.exists() || !insideUpdates(file)) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (e: Exception) {
            false
        }
    }

    // ------------------------------------------------------------ beep

    private fun beep(type: Int = ToneGenerator.TONE_PROP_BEEP, durationMs: Int = 120) {
        try {
            val t = tone ?: ToneGenerator(AudioManager.STREAM_NOTIFICATION, 80).also { tone = it }
            t.startTone(type, durationMs)
        } catch (e: RuntimeException) {
            // No audio route (or too many ToneGenerators): the haptic is enough.
            tone = null
        }
    }

    override fun onDestroy() {
        tone?.release()
        tone = null
        worker.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "uz.dreamdev.dreampos/device"
        private const val REQ_PHOTO = 0x5d01
        private const val REQ_CAMERA = 0x5d02
        private const val TARGET_LONG_SIDE = 3200
    }
}
