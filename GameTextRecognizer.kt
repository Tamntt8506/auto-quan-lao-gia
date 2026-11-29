package com.example.auto_quan

import android.graphics.Bitmap
import android.graphics.Rect
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions

class GameTextRecognizer {

    data class DetectedText(
        val text: String,
        val bounds: Rect?
    )

    private val recognizer = TextRecognition.getClient(
        TextRecognizerOptions.DEFAULT_OPTIONS
    )

    fun recognize(
        bitmap: Bitmap,
        onSuccess: (List<DetectedText>) -> Unit,
        onError: (Exception) -> Unit
    ) {
        val image = InputImage.fromBitmap(bitmap, 0)

        recognizer.process(image)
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
    }

    fun close() {
        recognizer.close()
    }
}
