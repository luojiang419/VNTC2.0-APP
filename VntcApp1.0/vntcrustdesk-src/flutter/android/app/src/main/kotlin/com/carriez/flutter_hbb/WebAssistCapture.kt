package com.carriez.flutter_hbb

import android.graphics.Bitmap
import android.media.Image
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.UUID

/** 一次投屏对应的浏览器画面缓存，停止共享时立即作废。 */
internal class WebAssistCapture {
    val id = UUID.randomUUID().toString()
    @Volatile var active = false
    @Volatile var frame: ByteArray? = null
        private set
    private var nextFrameAt = 0L
    private var pixels: Bitmap? = null
    private var packed: ByteBuffer? = null

    fun update(image: Image) {
        val now = SystemClock.elapsedRealtime()
        if (now < nextFrameAt) return
        nextFrameAt = now + 200
        val plane = image.planes.first()
        val bitmap = pixels?.takeIf { it.width == image.width && it.height == image.height }
            ?: Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888).also { pixels = it }
        val source = plane.buffer.duplicate().apply { rewind() }
        if (plane.rowStride == image.width * 4) {
            bitmap.copyPixelsFromBuffer(source)
        } else {
            // Android 允许最后一行省略填充字节，只复制有效像素。
            val size = bitmap.byteCount
            val buffer = packed?.takeIf { it.capacity() == size }
                ?: ByteBuffer.allocateDirect(size).also { packed = it }
            buffer.clear()
            for (row in 0 until image.height) {
                val start = row * plane.rowStride
                source.limit(start + image.width * 4)
                source.position(start)
                buffer.put(source)
            }
            buffer.flip()
            bitmap.copyPixelsFromBuffer(buffer)
        }
        val output = ByteArrayOutputStream()
        if (bitmap.compress(Bitmap.CompressFormat.JPEG, 65, output)) frame = output.toByteArray()
    }
}
