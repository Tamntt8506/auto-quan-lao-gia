package com.example.auto_quan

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
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager

/**
 * Fallback screen capture via MediaProjection for Android < 11 (API < 30),
 * which covers most Android 7-10 PC emulators and older phones.
 */
object ScreenCaptureHelper {

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var lastFrame: Bitmap? = null
    private var width: Int = 0
    private var height: Int = 0
    private var densityDpi: Int = 0
    private val mainHandler = Handler(Looper.getMainLooper())

    val isReady: Boolean
        get() = mediaProjection != null && imageReader != null

    private fun readRealMetrics(context: Context): Triple<Int, Int, Int> {
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        if (wm != null) {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            if (metrics.widthPixels > 0 && metrics.heightPixels > 0) {
                return Triple(
                    metrics.widthPixels,
                    metrics.heightPixels,
                    metrics.densityDpi.coerceAtLeast(160)
                )
            }
        }
        val dm = context.resources.displayMetrics
        return Triple(
            dm.widthPixels.coerceAtLeast(1),
            dm.heightPixels.coerceAtLeast(1),
            dm.densityDpi.coerceAtLeast(160)
        )
    }

    fun init(context: Context, resultCode: Int, data: Intent): Boolean {
        release()
        val manager = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as? MediaProjectionManager ?: return false
        val projection = try {
            manager.getMediaProjection(resultCode, data)
        } catch (_: Exception) {
            null
        } ?: return false

        val (w, h, dpi) = readRealMetrics(context)
        width = w
        height = h
        densityDpi = dpi

        return try {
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
            true
        } catch (_: Exception) {
            try {
                projection.stop()
            } catch (_: Exception) {
            }
            release()
            false
        }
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
                        if (mediaProjection == null || imageReader == null) {
                            callback(null, "MEDIA_PROJECTION_NOT_GRANTED")
                            return@postDelayed
                        }
                        var retryImage: Image? = null
                        try {
                            retryImage = imageReader?.acquireLatestImage()
                            val bmp = if (retryImage != null) {
                                imageToBitmap(retryImage)?.also { updateLastFrame(it) }
                            } else {
                                copyLastFrame()
                            }
                            if (bmp == null) {
                                callback(null, "CAPTURE_BITMAP_FAILED")
                            } else {
                                callback(bmp, null)
                            }
                        } catch (_: Exception) {
                            callback(null, "CAPTURE_BITMAP_FAILED")
                        } finally {
                            retryImage?.close()
                        }
                    }, 180)
                    return@post
                }
                val bmp = imageToBitmap(image)?.also { updateLastFrame(it) }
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

    private fun updateLastFrame(bmp: Bitmap) {
        if (bmp.isRecycled) return
        val copy = try {
            bmp.copy(Bitmap.Config.ARGB_8888, false)
        } catch (_: Exception) {
            null
        }
        if (copy != null) {
            lastFrame?.recycle()
            lastFrame = copy
        }
    }

    private fun copyLastFrame(): Bitmap? {
        val cached = lastFrame ?: return null
        if (cached.isRecycled) return null
        return try {
            cached.copy(Bitmap.Config.ARGB_8888, false)
        } catch (_: Exception) {
            null
        }
    }

    private fun imageToBitmap(image: Image): Bitmap? {
        val plane = image.planes.firstOrNull() ?: return null
        val imgW = image.width.coerceAtLeast(1)
        val imgH = image.height.coerceAtLeast(1)
        val buffer = plane.buffer
        buffer.rewind()
        val pixelStride = plane.pixelStride.coerceAtLeast(4)
        val rowStride = plane.rowStride
        val rowPadding = rowStride - pixelStride * imgW
        if (rowPadding <= 0 && buffer.remaining() >= imgW * imgH * pixelStride) {
            val bitmap = Bitmap.createBitmap(imgW, imgH, Bitmap.Config.ARGB_8888)
            bitmap.copyPixelsFromBuffer(buffer)
            return bitmap
        }

        // Row-by-row copy avoids BufferUnderflow when trailing row padding is omitted.
        val bitmap = Bitmap.createBitmap(imgW, imgH, Bitmap.Config.ARGB_8888)
        val rowBytes = imgW * pixelStride
        val tightBuffer = java.nio.ByteBuffer.allocateDirect(rowBytes * imgH)
        val rowScratch = ByteArray(rowBytes)
        val limit = buffer.limit()
        for (row in 0 until imgH) {
            val offset = row * rowStride
            if (offset + rowBytes > limit) {
                bitmap.recycle()
                return null
            }
            buffer.position(offset)
            buffer.get(rowScratch, 0, rowBytes)
            tightBuffer.put(rowScratch)
        }
        tightBuffer.rewind()
        bitmap.copyPixelsFromBuffer(tightBuffer)
        return bitmap
    }

    fun release() {
        mainHandler.removeCallbacksAndMessages(null)
        lastFrame?.recycle()
        lastFrame = null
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
