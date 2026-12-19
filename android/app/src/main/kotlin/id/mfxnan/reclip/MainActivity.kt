package id.mfxnan.reclip

import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.PointF
import android.media.FaceDetector
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val otaChannel = "id.mfxnan.reclip/ota"
    private val visionChannel = "id.mfxnan.reclip/vision"
    private val ytdlpChannel = "id.mfxnan.reclip/ytdlp"
    private val mediaChannel = "id.mfxnan.reclip/media"

    private val ioExecutor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, otaChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstallPackages" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "openInstallSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            )
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                        }
                        result.success(true)
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "APK path is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val apkFile = File(path)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, visionChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "detectFaceCenterX" -> {
                        val imagePath = call.argument<String>("path")
                        if (imagePath.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            val center = try {
                                detectNormalizedFaceCenterX(imagePath)
                            } catch (_: Exception) {
                                null
                            }
                            mainHandler.post { result.success(center) }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ytdlpChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "download" -> {
                        val url = call.argument<String>("url")
                        val outDir = call.argument<String>("outDir")
                        val cookie = call.argument<String>("cookie")
                        if (url.isNullOrBlank() || outDir.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "url and outDir are required", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                YoutubeDL.init(applicationContext)
                                val jobDir = File(outDir, "ytdl_${System.currentTimeMillis()}")
                                jobDir.mkdirs()

                                val request = YoutubeDLRequest(url).apply {
                                    addOption("-f", "best[ext=mp4][height<=1080]/best[ext=mp4]/best")
                                    addOption("--no-playlist")
                                    addOption("--no-mtime")
                                    addOption("--no-part")
                                    addOption(
                                        "--user-agent",
                                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
                                    )
                                    if (!cookie.isNullOrBlank()) {
                                        addOption("--add-header", "Cookie:${cookie.trim()}")
                                    }
                                    addOption("-o", "${jobDir.absolutePath}/%(id)s.%(ext)s")
                                }
                                YoutubeDL.execute(request, null, null)

                                val downloaded = jobDir.listFiles()
                                    ?.firstOrNull { it.isFile && it.length() > 0 }
                                if (downloaded == null) {
                                    mainHandler.post {
                                        result.error("YTDLP_EMPTY", "File video tidak ditemukan setelah download.", null)
                                    }
                                    return@execute
                                }
                                mainHandler.post {
                                    result.success(mapOf("filePath" to downloaded.absolutePath))
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("YTDLP_ERROR", e.message ?: "yt-dlp failed", null)
                                }
                            }
                        }
                    }

                    "updateYtDlp" -> {
                        ioExecutor.execute {
                            try {
                                YoutubeDL.init(applicationContext)
                                val status = YoutubeDL.updateYoutubeDL(
                                    applicationContext,
                                    YoutubeDL.UpdateChannel.STABLE
                                )
                                mainHandler.post {
                                    result.success(status?.name ?: "ALREADY_UP_TO_DATE")
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("YTDLP_UPDATE_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToGallery" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "path is required", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                val savedUri = saveVideoToMediaStore(File(path))
                                mainHandler.post { result.success(savedUri) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("GALLERY_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun saveVideoToMediaStore(sourceFile: File): String {
        if (!sourceFile.exists()) throw IllegalArgumentException("File tidak ditemukan.")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, sourceFile.name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/Reclip")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Gagal membuat entri MediaStore.")
            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw IllegalStateException("Gagal menulis video ke Galeri.")

            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return uri.toString()
        } else {
            val moviesDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES),
                "Reclip"
            )
            if (!moviesDir.exists()) moviesDir.mkdirs()
            val target = File(moviesDir, sourceFile.name)
            sourceFile.copyTo(target, overwrite = true)
            return target.absolutePath
        }
    }

    private fun detectNormalizedFaceCenterX(imagePath: String): Double? {
        val opts = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val bitmap = BitmapFactory.decodeFile(imagePath, opts) ?: return null
        return try {
            val usableBitmap = if (bitmap.width % 2 != 0) {
                Bitmap.createBitmap(bitmap, 0, 0, bitmap.width - 1, bitmap.height)
            } else {
                bitmap
            }
            val faces = arrayOfNulls<FaceDetector.Face>(3)
            val detector = FaceDetector(usableBitmap.width, usableBitmap.height, 3)
            val count = detector.findFaces(usableBitmap, faces)
            if (count <= 0 || faces[0] == null) {
                null
            } else {
                val mid = PointF()
                faces[0]!!.getMidPoint(mid)
                (mid.x / usableBitmap.width.toFloat()).toDouble().coerceIn(0.0, 1.0)
            }
        } finally {
            bitmap.recycle()
        }
    }
}
