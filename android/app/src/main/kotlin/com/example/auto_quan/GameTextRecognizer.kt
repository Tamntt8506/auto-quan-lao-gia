package com.example.auto_quan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import com.google.mlkit.common.sdkinternal.MlKitContext
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions

class GameTextRecognizer(private val context: Context) {

    data class DetectedText(
        val text: String,
        val bounds: Rect?
    )

    private var recognizer: TextRecognizer? = null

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
        } catch (t: Throwable) {
            onError(if (t is Exception) t else RuntimeException(t))
        }
    }

    fun close() {
        try {
            recognizer?.close()
        } catch (_: Throwable) {
        }
        recognizer = null
    }
}
