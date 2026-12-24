package com.veyra.secure_identity_flutter

import android.app.Activity
import android.content.Context
import android.hardware.display.DisplayManager
import android.view.Display
import android.view.WindowManager
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class SecureIdentityFlutterPlugin : FlutterPlugin, MethodCallHandler, ActivityAware {
    private lateinit var visionChannel: MethodChannel
    private lateinit var protectionChannel: MethodChannel
    private var applicationContext: Context? = null
    private var activity: Activity? = null
    private var faceDetector: FaceDetector? = null
    private var textRecognizer: TextRecognizer? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        visionChannel = MethodChannel(binding.binaryMessenger, "com.veyra.secure_identity_flutter/vision")
        visionChannel.setMethodCallHandler(this)
        protectionChannel = MethodChannel(binding.binaryMessenger, "com.veyra.secure_identity_flutter/capture_protection")
        protectionChannel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        visionChannel.setMethodCallHandler(null)
        protectionChannel.setMethodCallHandler(null)
        applicationContext = null
        activity = null
        closeFaceDetector()
        closeTextRecognizer()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    private fun isScreenBeingRecorded(): Boolean {
        val ctx = activity ?: applicationContext ?: return false
        val dm = ctx.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return false
        return dm.displays.any { display ->
            display.displayId != Display.DEFAULT_DISPLAY && display.state == Display.STATE_ON
        }
    }

    private fun getFaceDetector(): FaceDetector {
        return faceDetector ?: FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_ALL)
                .setMinFaceSize(0.15f)
                .build()
        ).also { faceDetector = it }
    }

    private fun getTextRecognizer(): TextRecognizer {
        return textRecognizer ?: TextRecognition.getClient(
            TextRecognizerOptions.DEFAULT_OPTIONS
        ).also { textRecognizer = it }
    }

    private fun closeFaceDetector() {
        faceDetector?.close()
        faceDetector = null
    }

    private fun closeTextRecognizer() {
        textRecognizer?.close()
        textRecognizer = null
    }

    private fun parseInputImage(call: MethodCall): InputImage? {
        val bytes = call.argument<ByteArray>("bytes") ?: return null
        val width = call.argument<Int>("width") ?: return null
        val height = call.argument<Int>("height") ?: return null
        val rotationDegrees = call.argument<Int>("rotationDegrees") ?: 0
        if (width <= 0 || height <= 0 || bytes.isEmpty()) return null
        return InputImage.fromByteArray(
            bytes,
            width,
            height,
            rotationDegrees,
            InputImage.IMAGE_FORMAT_NV21
        )
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "detectFaces" -> {
                val image = parseInputImage(call)
                if (image == null) {
                    result.success(emptyList<Map<String, Any>>())
                    return
                }
                getFaceDetector().process(image)
                    .addOnSuccessListener { faces ->
                        val payload = faces.map { face ->
                            val map = mutableMapOf<String, Any>(
                                "left" to face.boundingBox.left.toDouble(),
                                "top" to face.boundingBox.top.toDouble(),
                                "right" to face.boundingBox.right.toDouble(),
                                "bottom" to face.boundingBox.bottom.toDouble(),
                                "headEulerAngleY" to face.headEulerAngleY.toDouble()
                            )
                            face.leftEyeOpenProbability?.let {
                                map["leftEyeOpenProbability"] = it.toDouble()
                            }
                            face.rightEyeOpenProbability?.let {
                                map["rightEyeOpenProbability"] = it.toDouble()
                            }
                            map
                        }
                        result.success(payload)
                    }
                    .addOnFailureListener { err ->
                        result.error("VISION_FACE_ERROR", err.message, null)
                    }
            }
            "recognizeText" -> {
                val image = parseInputImage(call)
                if (image == null) {
                    result.success(mapOf("text" to "", "blocks" to emptyList<Map<String, Any>>()))
                    return
                }
                getTextRecognizer().process(image)
                    .addOnSuccessListener { visionText ->
                        val blocks = visionText.textBlocks.mapNotNull { block ->
                            val box = block.boundingBox ?: return@mapNotNull null
                            mapOf(
                                "text" to block.text,
                                "left" to box.left.toDouble(),
                                "top" to box.top.toDouble(),
                                "right" to box.right.toDouble(),
                                "bottom" to box.bottom.toDouble()
                            )
                        }
                        result.success(mapOf("text" to visionText.text, "blocks" to blocks))
                    }
                    .addOnFailureListener { err ->
                        result.error("VISION_TEXT_ERROR", err.message, null)
                    }
            }
            "closeFaceDetector" -> {
                closeFaceDetector()
                result.success(null)
            }
            "closeTextRecognizer" -> {
                closeTextRecognizer()
                result.success(null)
            }
            "enable" -> {
                val act = activity
                if (act == null) {
                    result.success(false)
                    return
                }
                act.runOnUiThread {
                    act.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(true)
                }
            }
            "disable" -> {
                val act = activity
                if (act == null) {
                    result.success(true)
                    return
                }
                act.runOnUiThread {
                    act.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(true)
                }
            }
            "deviceInfo" -> {
                val appVersion = try {
                    applicationContext?.let { it.packageManager.getPackageInfo(it.packageName, 0).versionName }
                } catch (_: Exception) {
                    null
                }
                result.success(
                    mapOf(
                        "make" to android.os.Build.MANUFACTURER,
                        "model" to android.os.Build.MODEL,
                        "osName" to "Android",
                        "osVersion" to android.os.Build.VERSION.RELEASE,
                        "appVersion" to (appVersion ?: "")
                    )
                )
            }
            "isRecording" -> {
                result.success(isScreenBeingRecorded())
            }
            else -> result.notImplemented()
        }
    }
}
