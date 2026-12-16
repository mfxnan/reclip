package id.mfxnan.reclip

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.PointF
import android.media.FaceDetector
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val otaChannel = "id.mfxnan.reclip/ota"
    private val visionChannel = "id.mfxnan.reclip/vision"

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
                        try {
                            result.success(detectNormalizedFaceCenterX(imagePath))
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun detectNormalizedFaceCenterX(imagePath: String): Double? {
        val opts = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val bitmap = BitmapFactory.decodeFile(imagePath, opts) ?: return null
        return try {
            // FaceDetector requires even width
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
