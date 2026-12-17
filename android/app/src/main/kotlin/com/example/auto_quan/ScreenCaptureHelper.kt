package com.example.auto_quan

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.Looper

/**
 * Fallback screen capture via MediaProjection for Android < 11 (API < 30),
 * which covers most Android 7-10 PC emulators and older phones.
 */
object ScreenCaptureHelper {

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var width: Int = 0
    private var height: Int = 0
    private var densityDpi: Int = 0
    private val mainHandler = Handler(Looper.getMainLooper())

    val isReady: Boolean
        get() = mediaProjection != null && imageReader != null

    fun init(context: Context, resultCode: Int, data: Intent): Boolean {
        release()
        val manager = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as? MediaProjectionManager ?: return false
        val projection = try {
            manager.getMediaProjection(resultCode, data)
        } catch (_: Exception) {
            null
        } ?: return false

        val metrics = context.resources.displayMetrics
        width = metrics.widthPixels.coerceAtLeast(1)
        height = metrics.heightPixels.coerceAtLeast(1)
        densityDpi = metrics.densityDpi.coerceAtLeast(160)

        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                release()
            }
        }, mainHandler)

        val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
        val display = projection.createVirtualDisplay(
            "auto_quan_capture",
            width,
            height,
            densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            mainHandler
        )

        mediaProjection = projection
        imageReader = reader
        virtualDisplay = display
        return true
    }

    fun captureBitmap(callback: (Bitmap?, String?) -> Unit) {
        val reader = imageReader
        if (mediaProjection == null || reader == null) {
            callback(null, "MEDIA_PROJECTION_NOT_GRANTED")
            return
        }

        mainHandler.post {
            var image: Image? = null
            try {
                image = reader.acquireLatestImage()
                if (image == null) {
                    // Retry once briefly if no new frame has been queued yet.
                    mainHandler.postDelayed({
                        var retryImage: Image? = null
                        try {
                            retryImage = imageReader?.acquireLatestImage()
                            if (retryImage == null) {
                                callback(null, "CAPTURE_BITMAP_FAILED")
                            } else {
                                callback(imageToBitmap(retryImage), null)
                            }
                        } catch (_: Exception) {
                            callback(null, "CAPTURE_BITMAP_FAILED")
                        } finally {
                            retryImage?.close()
                        }
                    }, 180)
                    return@post
                }
                val bmp = imageToBitmap(image)
                if (bmp == null) {
                    callback(null, "CAPTURE_BITMAP_FAILED")
                } else {
                    callback(bmp, null)
                }
            } catch (_: Exception) {
                callback(null, "CAPTURE_BITMAP_FAILED")
            } finally {
                image?.close()
            }
        }
    }

    private fun imageToBitmap(image: Image): Bitmap? {
        val plane = image.planes.firstOrNull() ?: return null
        val buffer = plane.buffer
        val pixelStride = plane.pixelStride
        val rowStride = plane.rowStride
        val rowPadding = rowStride - pixelStride * width
        val fullWidth = width + if (pixelStride > 0) rowPadding / pixelStride else 0
        val raw = Bitmap.createBitmap(fullWidth.coerceAtLeast(width), height, Bitmap.Config.ARGB_8888)
        raw.copyPixelsFromBuffer(buffer)
        if (raw.width == width) return raw
        val cropped = Bitmap.createBitmap(raw, 0, 0, width, height)
        raw.recycle()
        return cropped
    }

    fun release() {
        try {
            virtualDisplay?.release()
        } catch (_: Exception) {
        }
        virtualDisplay = null
        try {
            imageReader?.close()
        } catch (_: Exception) {
        }
        imageReader = null
        try {
            mediaProjection?.stop()
        } catch (_: Exception) {
        }
        mediaProjection = null
    }
}
