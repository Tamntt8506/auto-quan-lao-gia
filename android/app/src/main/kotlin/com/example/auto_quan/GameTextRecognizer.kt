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
        try {
            val client = getOrCreateRecognizer()
            val image = InputImage.fromBitmap(bitmap, 0)

            client.process(image)
                .addOnSuccessListener { result ->
                    val detected = result.textBlocks.flatMap { block ->
                        block.lines.map { line ->
                            DetectedText(
                                line.text,
                                line.boundingBox
                            )
                        }
                    }

                    onSuccess(detected)
                }
                .addOnFailureListener { error ->
                    onError(error)
                }
                .addOnCanceledListener {
                    onError(CancellationException("Text recognition canceled"))
                }
        } catch (t: Throwable) {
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
