package com.example.auto_quan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import com.google.mlkit.common.sdkinternal.MlKitContext
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.util.concurrent.CancellationException

import kotlin.math.roundToInt

class GameTextRecognizer(private val context: Context) {

    data class DetectedText(
        val text: String,
        val bounds: Rect?
    )

    private var recognizer: TextRecognizer? = null
    @Volatile
    private var closed = false

    private fun getOrCreateRecognizer(): TextRecognizer {
        recognizer?.let { return it }
        try {
            MlKitContext.initializeIfNeeded(context.applicationContext)
        } catch (_: Throwable) {
        }
        return TextRecognition.getClient(
            TextRecognizerOptions.DEFAULT_OPTIONS
        ).also { recognizer = it }
    }

    fun recognize(
        bitmap: Bitmap,
        onSuccess: (List<DetectedText>) -> Unit,
        onError: (Exception) -> Unit
    ) {
        if (closed || bitmap.isRecycled) {
            onError(CancellationException("Recognizer closed or bitmap recycled"))
            return
        }
        var scaledBitmap: Bitmap? = null
        try {
            val origW = bitmap.width
            val origH = bitmap.height
            val scaleX: Float
            val scaleY: Float
            val inputBitmap: Bitmap
            if (origW > 720 && origH > 0) {
                val targetW = 720
                val targetH = (origH.toFloat() * targetW / origW).roundToInt().coerceAtLeast(1)
                scaledBitmap = Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
                inputBitmap = scaledBitmap
                scaleX = origW.toFloat() / targetW.toFloat()
                scaleY = origH.toFloat() / targetH.toFloat()
            } else {
                inputBitmap = bitmap
                scaleX = 1f
                scaleY = 1f
            }

            val client = getOrCreateRecognizer()
            val image = InputImage.fromBitmap(inputBitmap, 0)

            client.process(image)
                .addOnSuccessListener { result ->
                    scaledBitmap?.let { if (!it.isRecycled) it.recycle() }
                    val detected = result.textBlocks.flatMap { block ->
                        block.lines.map { line ->
                            val rawBox = line.boundingBox
                            val mappedBox = if (rawBox != null && (scaleX != 1f || scaleY != 1f)) {
                                Rect(
                                    (rawBox.left * scaleX).roundToInt(),
                                    (rawBox.top * scaleY).roundToInt(),
                                    (rawBox.right * scaleX).roundToInt(),
                                    (rawBox.bottom * scaleY).roundToInt()
                                )
                            } else {
                                rawBox
                            }
                            DetectedText(line.text, mappedBox)
                        }
                    }

                    onSuccess(detected)
                }
                .addOnFailureListener { error ->
                    scaledBitmap?.let { if (!it.isRecycled) it.recycle() }
                    onError(error)
                }
                .addOnCanceledListener {
                    scaledBitmap?.let { if (!it.isRecycled) it.recycle() }
                    onError(CancellationException("Text recognition canceled"))
                }
        } catch (t: Throwable) {
            scaledBitmap?.let { if (!it.isRecycled) it.recycle() }
            onError(if (t is Exception) t else RuntimeException(t))
        }
    }

    fun close() {
        closed = true
        try {
            recognizer?.close()
        } catch (_: Throwable) {
        }
        recognizer = null
    }
}
