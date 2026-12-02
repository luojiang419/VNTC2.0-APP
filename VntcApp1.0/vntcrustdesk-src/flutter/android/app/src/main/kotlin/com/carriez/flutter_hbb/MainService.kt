package com.carriez.flutter_hbb

import ffi.FFI

/**
 * Capture screen,get video and audio,send to rust.
 * Dispatch notifications
 *
 * Inspired by [droidVNC-NG] https://github.com/bk138/droidVNC-NG
 */

import android.Manifest
import android.annotation.SuppressLint
import android.app.*
import android.app.PendingIntent.FLAG_IMMUTABLE
import android.app.PendingIntent.FLAG_UPDATE_CURRENT
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.content.res.Configuration.ORIENTATION_LANDSCAPE
import android.graphics.Color
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR
import android.hardware.display.VirtualDisplay
import android.media.*
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.util.DisplayMetrics
import android.util.Log
import android.view.Surface
import android.view.Surface.FRAME_RATE_COMPATIBILITY_DEFAULT
import android.view.WindowManager
import androidx.annotation.Keep
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import top.wherewego.vnt_app.R
import top.wherewego.vnt_app.MainActivity as VntMainActivity
import io.flutter.embedding.android.FlutterActivity
import java.util.concurrent.Executors
import kotlin.concurrent.thread
import org.json.JSONException
import org.json.JSONObject
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

const val DEFAULT_NOTIFY_TITLE = "RustDesk"
const val DEFAULT_NOTIFY_TEXT = "Service is running"
const val DEFAULT_NOTIFY_ID = 1
const val NOTIFY_ID_OFFSET = 100

const val MIME_TYPE = MediaFormat.MIMETYPE_VIDEO_VP9

// video const

const val MAX_SCREEN_SIZE = 1200

const val VIDEO_KEY_BIT_RATE = 1024_000
const val VIDEO_KEY_FRAME_RATE = 30

class MainService : Service() {

    @Keep
    @RequiresApi(Build.VERSION_CODES.N)
    fun rustPointerInput(kind: Int, mask: Int, x: Int, y: Int) {
        if (!isReady) return
        if (!powerManager.isInteractive) {
            if (kind == 0 || mask == LEFT_DOWN) {
                wakeScreenForAssistance()
            }
            return
        }
        if (!keyguardManager.isDeviceLocked) {
            when (kind) {
                0 -> { // touch
                    InputService.ctx?.onTouchInput(mask, x, y)
                }
                1 -> { // mouse
                    InputService.ctx?.onMouseInput(mask, x, y)
                }
                else -> {
                }
            }
        }
    }

    @Keep
    @RequiresApi(Build.VERSION_CODES.N)
    fun rustKeyEventInput(input: ByteArray) {
        if (isReady && powerManager.isInteractive && !keyguardManager.isDeviceLocked) {
            InputService.ctx?.onKeyEvent(input)
        }
    }

    @Keep
    fun rustGetByName(name: String): String {
        return when (name) {
            "screen_size" -> {
                JSONObject().apply {
                    put("width",SCREEN_INFO.width)
                    put("height",SCREEN_INFO.height)
                    put("scale",SCREEN_INFO.scale)
                }.toString()
            }
            "is_start" -> {
                isStart.toString()
            }
            else -> ""
        }
    }

    @Keep
    fun rustSetByName(name: String, arg1: String, arg2: String) {
        when (name) {
            "add_connection" -> {
                try {
                    val jsonObject = JSONObject(arg1)
                    val id = jsonObject["id"] as Int
                    val username = jsonObject["name"] as String
                    val peerId = jsonObject["peer_id"] as String
                    val authorized = jsonObject["authorized"] as Boolean
                    val isFileTransfer = jsonObject["is_file_transfer"] as Boolean
                    val type = if (isFileTransfer) {
                        translate("Transfer file")
                    } else {
                        translate("Share screen")
                    }
                    if (authorized) {
                        val sharesScreen = !isFileTransfer && !jsonObject.optBoolean("is_terminal") &&
                            !jsonObject.optBoolean("is_view_camera") && jsonObject.optString("port_forward").isEmpty()
                        if (sharesScreen && isReady) {
                            wakeScreenForAssistance()
                            startCapture()
                        }
                        onClientAuthorizedNotification(id, type, username, peerId)
                    } else {
                        loginRequestNotification(id, type, username, peerId)
                    }
                } catch (e: JSONException) {
                    e.printStackTrace()
                }
            }
            "update_voice_call_state" -> {
                try {
                    val jsonObject = JSONObject(arg1)
                    val id = jsonObject["id"] as Int
                    val username = jsonObject["name"] as String
                    val peerId = jsonObject["peer_id"] as String
                    val inVoiceCall = jsonObject["in_voice_call"] as Boolean
                    val incomingVoiceCall = jsonObject["incoming_voice_call"] as Boolean
                    if (!inVoiceCall) {
                        if (incomingVoiceCall) {
                            voiceCallRequestNotification(id, "Voice Call Request", username, peerId)
                        } else {
                            if (!audioRecordHandle.switchOutVoiceCall(mediaProjection)) {
                                Log.e(logTag, "switchOutVoiceCall fail")
                                MainActivity.flutterMethodChannel?.invokeMethod("msgbox", mapOf(
                                    "type" to "custom-nook-nocancel-hasclose-error",
                                    "title" to "Voice call",
                                    "text" to "Failed to switch out voice call."))
                            }
                        }
                    } else {
                        if (!audioRecordHandle.switchToVoiceCall(mediaProjection)) {
                            Log.e(logTag, "switchToVoiceCall fail")
                            MainActivity.flutterMethodChannel?.invokeMethod("msgbox", mapOf(
                                "type" to "custom-nook-nocancel-hasclose-error",
                                "title" to "Voice call",
                                "text" to "Failed to switch to voice call."))
                        }
                    }
                } catch (e: JSONException) {
                    e.printStackTrace()
                }
            }
            "stop_capture" -> {
                Log.d(logTag, "from rust:stop_capture")
                stopCapture()
            }
            "half_scale" -> {
                val halfScale = arg1.toBoolean()
                if (isHalfScale != halfScale) {
                    isHalfScale = halfScale
                    updateScreenInfo(resources.configuration.orientation)
                }
                
            }
            else -> {
            }
        }
    }

    private var serviceLooper: Looper? = null
    private var serviceHandler: Handler? = null

    private val powerManager: PowerManager by lazy { applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager }
    private val keyguardManager by lazy { getSystemService(KEYGUARD_SERVICE) as KeyguardManager }
    private val wakeLock: PowerManager.WakeLock by lazy { powerManager.newWakeLock(PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.SCREEN_BRIGHT_WAKE_LOCK, "rustdesk:wakelock")}

    @Synchronized
    private fun wakeScreenForAssistance() {
        if (!powerManager.isInteractive && !wakeLock.isHeld) {
            wakeLock.acquire(5000L)
            Log.i(logTag, "Requested screen wake for remote assistance")
        }
    }

    companion object {
        @Volatile
        private var _isReady = false // active media projection session status
        @Volatile
        private var _isStart = false // screen capture start status
        @Volatile
        private var _isAudioStart = false // audio capture start status
        @Volatile
        private var instance: MainService? = null
        @Volatile
        private var _projectionState = "idle"
        @Volatile
        private var _projectionError = ""

        val isReady: Boolean
            get() = _isReady
        val isStart: Boolean
            get() = _isStart
        val isAudioStart: Boolean
            get() = _isAudioStart
        val isServiceRunning: Boolean
            get() = instance?.destroying == false
        val projectionState: String
            get() = _projectionState
        val projectionError: String
            get() = _projectionError

        @JvmStatic
        fun markProjectionRequestStarted() {
            _projectionState = "requesting"
            _projectionError = ""
        }

        @JvmStatic
        fun markProjectionRequestCancelled() {
            _projectionState = "cancelled"
            _projectionError = "用户取消了屏幕录制授权"
            _isReady = false
        }

        @JvmStatic
        fun markProjectionRequestFailed(reason: String) {
            _projectionState = "error"
            _projectionError = reason
            _isReady = false
        }

        @JvmStatic
        fun stop(context: Context) {
            instance?.destroy() ?: context.stopService(Intent(context, MainService::class.java))
        }

        @JvmStatic fun webHost(): MainService =
            instance?.takeIf { isReady && !it.destroying } ?: error("请先在本机启动屏幕共享")

        @JvmStatic fun startAuthorizedCapture(): Boolean =
            instance?.takeIf { isReady && !it.destroying }?.startCapture() == true
    }

    private val logTag = "LOG_SERVICE"
    private val useVP9 = false
    private val binder = LocalBinder()

    private var reuseVirtualDisplay = Build.VERSION.SDK_INT > 33

    // video
    private var mediaProjection: MediaProjection? = null
    @Volatile private var webCapture: WebAssistCapture? = null
    private var nativeCaptureRequested = false

    @Synchronized
    fun beginWebCapture(): String {
        check(isReady && InputService.isOpen) { "请先授权屏幕录制并连接无障碍输入服务" }
        val capture = WebAssistCapture()
        webCapture = capture
        return capture.id
    }

    @Synchronized
    fun activateWebCapture(id: String) {
        check(webCapture?.id == id && isReady && !keyguardManager.isKeyguardLocked &&
            powerManager.isInteractive && startSharedCapture()) { "请在被控手机上解锁并重新发起协助" }
        webCapture?.active = true
    }

    @Synchronized
    fun endWebCapture(id: String) {
        if (webCapture?.id != id) return
        webCapture = null
        if (isStart && !nativeCaptureRequested) stopSharedCapture()
    }

    fun webFrame(id: String): ByteArray? {
        val capture = webCapture
        check(capture != null && capture.id == id && isReady && powerManager.isInteractive &&
            !keyguardManager.isKeyguardLocked) { "网页协助已结束或设备已锁屏" }
        return capture.frame
    }

    fun webGesture(id: String, points: List<Double>, duration: Long): Boolean {
        if (webFrame(id) == null || points.size != 4 ||
            points.any { !it.isFinite() || it !in 0.0..1.0 }) return false
        val width = (SCREEN_INFO.width * SCREEN_INFO.scale - 1).coerceAtLeast(0)
        val height = (SCREEN_INFO.height * SCREEN_INFO.scale - 1).coerceAtLeast(0)
        val path = android.graphics.Path().apply {
            moveTo((points[0] * width).toFloat(), (points[1] * height).toFloat())
            lineTo((points[2] * width).toFloat(), (points[3] * height).toFloat())
        }
        return InputService.ctx?.webGesture(path, duration.coerceIn(50, 1500)) == true
    }
    private var destroying = false
    private var surface: Surface? = null
    private val sendVP9Thread = Executors.newSingleThreadExecutor()
    private var videoEncoder: MediaCodec? = null
    private var imageReader: ImageReader? = null
    private var virtualDisplay: VirtualDisplay? = null

    private val mediaProjectionCallback = object : MediaProjection.Callback() {
        override fun onStop() {
            Log.w(logTag, "MediaProjection session stopped by the system or user")
            val handleStop = Runnable {
                _projectionState = "stopped"
                _projectionError = "屏幕共享已被系统或用户停止"
                releaseMediaProjection(stopProjection = false)
                VntMainActivity.notifyRustdeskMethod(
                    "on_media_projection_stopped",
                    mapOf("reason" to "projection_stopped")
                )
                stopSelf()
            }
            serviceHandler?.post(handleStop) ?: handleStop.run()
        }
    }

    // audio
    private val audioRecordHandle = AudioRecordHandle(this, { isStart }, { isAudioStart })

    // notification
    private lateinit var notificationManager: NotificationManager
    private lateinit var notificationChannel: String
    private lateinit var notificationBuilder: NotificationCompat.Builder

    override fun onCreate() {
        super.onCreate()
        instance = this
        destroying = false
        _isReady = false
        _isStart = false
        _isAudioStart = false
        Log.d(logTag,"MainService onCreate, sdk int:${Build.VERSION.SDK_INT} reuseVirtualDisplay:$reuseVirtualDisplay")
        FFI.init(this)
        HandlerThread("Service", Process.THREAD_PRIORITY_BACKGROUND).apply {
            start()
            serviceLooper = looper
            serviceHandler = Handler(looper)
        }
        updateScreenInfo(resources.configuration.orientation)
        initNotification()

        // keep the config dir same with flutter
        val prefs = applicationContext.getSharedPreferences(KEY_SHARED_PREFERENCES, FlutterActivity.MODE_PRIVATE)
        val configPath = prefs.getString(KEY_APP_DIR_CONFIG_PATH, "") ?: ""
        FFI.startServer(configPath, "")

        createForegroundNotification()
    }

    override fun onDestroy() {
        destroying = true
        if (_projectionState == "ready" || _projectionState == "capturing") {
            _projectionState = "stopped"
            _projectionError = ""
        }
        releaseMediaProjection(stopProjection = true)
        audioRecordHandle.destroy()
        sendVP9Thread.shutdownNow()
        serviceLooper?.quitSafely()
        serviceHandler = null
        serviceLooper = null
        if (instance === this) {
            instance = null
        }
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopService(Intent(this, FloatingWindowService::class.java))
        super.onDestroy()
        Log.d(logTag, "MainService destroyed and projection resources released")
    }

    private var isHalfScale: Boolean? = null;
    private fun updateScreenInfo(orientation: Int) {
        var w: Int
        var h: Int
        var dpi: Int
        val windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager

        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val m = windowManager.maximumWindowMetrics
            w = m.bounds.width()
            h = m.bounds.height()
            dpi = resources.configuration.densityDpi
        } else {
            val dm = DisplayMetrics()
            windowManager.defaultDisplay.getRealMetrics(dm)
            w = dm.widthPixels
            h = dm.heightPixels
            dpi = dm.densityDpi
        }

        val max = max(w,h)
        val min = min(w,h)
        if (orientation == ORIENTATION_LANDSCAPE) {
            w = max
            h = min
        } else {
            w = min
            h = max
        }
        Log.d(logTag,"updateScreenInfo:w:$w,h:$h")
        var scale = 1
        if (w != 0 && h != 0) {
            if (isHalfScale == true && (w > MAX_SCREEN_SIZE || h > MAX_SCREEN_SIZE)) {
                scale = 2
                w /= scale
                h /= scale
                dpi /= scale
            }
            if (SCREEN_INFO.width != w) {
                SCREEN_INFO.width = w
                SCREEN_INFO.height = h
                SCREEN_INFO.scale = scale
                SCREEN_INFO.dpi = dpi
                if (isStart) {
                    stopSharedCapture()
                    FFI.refreshScreen()
                    startSharedCapture()
                } else {
                    FFI.refreshScreen()
                }
            }

        }
    }

    override fun onBind(intent: Intent): IBinder {
        Log.d(logTag, "service onBind")
        return binder
    }

    inner class LocalBinder : Binder() {
        init {
            Log.d(logTag, "LocalBinder init")
        }

        fun getService(): MainService = this@MainService
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.d("whichService", "this service: ${Thread.currentThread()}")
        super.onStartCommand(intent, flags, startId)
        if (intent?.action == ACT_INIT_MEDIA_PROJECTION_AND_SERVICE) {
            createForegroundNotification()

            if (intent.getBooleanExtra(EXT_INIT_FROM_BOOT, false)) {
                FFI.startService()
            }
            Log.d(logTag, "service starting: ${startId}:${Thread.currentThread()}")
            intent.getParcelableExtra<Intent>(EXT_MEDIA_PROJECTION_RES_INTENT)?.let {
                initializeMediaProjection(it)
            } ?: let {
                Log.w(logTag, "MediaProjection token missing; consent must be requested by a visible Activity")
                _isReady = false
                _projectionState = "error"
                _projectionError = "缺少屏幕录制授权令牌"
                checkMediaPermission()
                VntMainActivity.notifyRustdeskMethod(
                    "on_media_projection_failed",
                    mapOf("reason" to "projection_token_missing")
                )
                stopSelf()
            }
        }
        return START_NOT_STICKY // don't use sticky (auto restart), the new service (from auto restart) will lose control
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        updateScreenInfo(newConfig.orientation)
    }

    private fun initializeMediaProjection(resultIntent: Intent): Boolean {
        if (mediaProjection != null ||
            virtualDisplay != null ||
            imageReader != null ||
            videoEncoder != null ||
            surface != null
        ) {
            releaseMediaProjection(stopProjection = true)
        }
        return try {
            val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val projection = manager.getMediaProjection(Activity.RESULT_OK, resultIntent)
                ?: throw IllegalStateException("MediaProjectionManager returned no projection")
            projection.registerCallback(mediaProjectionCallback, Handler(Looper.getMainLooper()))
            mediaProjection = projection
            _isReady = true
            _projectionState = "ready"
            _projectionError = ""
            checkMediaPermission()
            Log.i(logTag, "MediaProjection session initialized")
            true
        } catch (error: Exception) {
            mediaProjection = null
            _isReady = false
            _projectionState = "error"
            _projectionError = error.message ?: "屏幕录制会话初始化失败"
            checkMediaPermission()
            Log.e(logTag, "Failed to initialize MediaProjection", error)
            VntMainActivity.notifyRustdeskMethod(
                "on_media_projection_failed",
                mapOf("reason" to "projection_init_failed", "message" to (error.message ?: ""))
            )
            stopSelf()
            false
        }
    }

    @SuppressLint("WrongConstant")
    private fun createSurface(): Surface? {
        return if (useVP9) {
            // TODO
            null
        } else {
            Log.d(logTag, "ImageReader.newInstance:INFO:$SCREEN_INFO")
            imageReader =
                ImageReader.newInstance(
                    SCREEN_INFO.width,
                    SCREEN_INFO.height,
                    PixelFormat.RGBA_8888,
                    4
                ).apply {
                    setOnImageAvailableListener({ imageReader: ImageReader ->
                        try {
                            // If not call acquireLatestImage, listener will not be called again
                            imageReader.acquireLatestImage().use { image ->
                                if (image == null || !isStart) return@setOnImageAvailableListener
                                val planes = image.planes
                                val buffer = planes[0].buffer
                                buffer.rewind()
                                FFI.onVideoFrameUpdate(buffer)
                                webCapture?.takeIf { it.active && powerManager.isInteractive &&
                                    !keyguardManager.isKeyguardLocked }?.update(image)
                            }
                        } catch (ignored: java.lang.Exception) {
                        }
                    }, serviceHandler)
                }
            Log.d(logTag, "ImageReader.setOnImageAvailableListener done")
            imageReader?.surface
        }
    }

    fun onVoiceCallStarted(): Boolean {
        return audioRecordHandle.onVoiceCallStarted(mediaProjection)
    }

    fun onVoiceCallClosed(): Boolean {
        return audioRecordHandle.onVoiceCallClosed(mediaProjection)
    }

    @Synchronized
    fun startCapture(): Boolean {
        return startSharedCapture().also { nativeCaptureRequested = it }
    }

    @Synchronized
    private fun startSharedCapture(): Boolean {
        if (isStart) {
            return true
        }
        if (mediaProjection == null) {
            Log.w(logTag, "startCapture fail,mediaProjection is null")
            return false
        }
        
        updateScreenInfo(resources.configuration.orientation)
        Log.d(logTag, "Start Capture")
        surface = createSurface()
        if (surface == null) {
            Log.e(logTag, "startCapture failed: capture surface is null")
            return false
        }

        val displayStarted = if (useVP9) {
            startVP9VideoRecorder(mediaProjection!!)
        } else {
            startRawVideoRecorder(mediaProjection!!)
        }
        if (!displayStarted) {
            Log.e(logTag, "startCapture failed: virtual display was not created")
            stopSharedCapture()
            invalidateMediaProjection("virtual_display_failed")
            return false
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (!audioRecordHandle.createAudioRecorder(false, mediaProjection)) {
                Log.d(logTag, "createAudioRecorder fail")
            } else {
                Log.d(logTag, "audio recorder start")
                audioRecordHandle.startAudioRecorder()
            }
        }
        checkMediaPermission()
        _isStart = true
        _projectionState = "capturing"
        FFI.setFrameRawEnable("video",true)
        MainActivity.rdClipboardManager?.setCaptureStarted(_isStart)
        return true
    }

    @Synchronized
    fun stopCapture() {
        nativeCaptureRequested = false
        if (webCapture?.active != true) stopSharedCapture()
    }

    @Synchronized
    private fun stopSharedCapture() {
        Log.d(logTag, "Stop Capture")
        FFI.setFrameRawEnable("video",false)
        _isStart = false
        if (_isReady && _projectionState == "capturing") {
            _projectionState = "ready"
        }
        MainActivity.rdClipboardManager?.setCaptureStarted(_isStart)
        // release video
        try {
            if (reuseVirtualDisplay) {
                // The virtual display video projection can be paused by calling `setSurface(null)`.
                // https://developer.android.com/reference/android/hardware/display/VirtualDisplay.Callback
                // https://learn.microsoft.com/en-us/dotnet/api/android.hardware.display.virtualdisplay.callback.onpaused?view=net-android-34.0
                virtualDisplay?.setSurface(null)
            } else {
                virtualDisplay?.release()
            }
        } catch (error: Exception) {
            Log.w(logTag, "Failed to detach capture surface", error)
        }
        // suface needs to be release after `imageReader.close()` to imageReader access released surface
        // https://github.com/rustdesk/rustdesk/issues/4118#issuecomment-1515666629
        imageReader?.close()
        imageReader = null
        videoEncoder?.let {
            try {
                it.signalEndOfInputStream()
                it.stop()
            } catch (error: Exception) {
                Log.w(logTag, "Failed to stop video encoder cleanly", error)
            } finally {
                try {
                    it.release()
                } catch (error: Exception) {
                    Log.w(logTag, "Failed to release video encoder", error)
                }
            }
        }
        if (!reuseVirtualDisplay) {
            virtualDisplay = null
        }
        videoEncoder = null
        // suface needs to be release after `imageReader.close()` to imageReader access released surface
        // https://github.com/rustdesk/rustdesk/issues/4118#issuecomment-1515666629
        surface?.release()
        surface = null

        // release audio
        _isAudioStart = false
        audioRecordHandle.tryReleaseAudio()
    }

    fun destroy() {
        if (destroying) {
            return
        }
        Log.d(logTag, "destroy service")
        destroying = true
        _projectionState = "stopped"
        _projectionError = ""
        releaseMediaProjection(stopProjection = true)
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopService(Intent(this, FloatingWindowService::class.java))
        stopSelf()
    }

    @Synchronized
    private fun invalidateMediaProjection(reason: String) {
        _projectionState = "error"
        _projectionError = reason
        releaseMediaProjection(stopProjection = true)
        VntMainActivity.notifyRustdeskMethod(
            "on_media_projection_failed",
            mapOf("reason" to reason)
        )
        stopSelf()
    }

    @Synchronized
    private fun releaseMediaProjection(stopProjection: Boolean) {
        val projection = mediaProjection
        mediaProjection = null
        _isReady = false
        _isAudioStart = false
        webCapture = null
        stopCapture()
        try {
            virtualDisplay?.release()
        } catch (error: Exception) {
            Log.w(logTag, "Failed to release virtual display", error)
        }
        virtualDisplay = null

        if (projection != null) {
            try {
                projection.unregisterCallback(mediaProjectionCallback)
            } catch (error: Exception) {
                Log.d(logTag, "MediaProjection callback was already unregistered", error)
            }
            if (stopProjection) {
                try {
                    projection.stop()
                } catch (error: Exception) {
                    Log.w(logTag, "Failed to stop MediaProjection cleanly", error)
                }
            }
        }
        checkMediaPermission()
    }

    fun checkMediaPermission(): Boolean {
        Handler(Looper.getMainLooper()).post {
            VntMainActivity.notifyRustdeskStateChange("media", isReady)
        }
        Handler(Looper.getMainLooper()).post {
            VntMainActivity.notifyRustdeskStateChange("input", InputService.isOpen)
        }
        return isReady
    }

    private fun startRawVideoRecorder(mp: MediaProjection): Boolean {
        Log.d(logTag, "startRawVideoRecorder,screen info:$SCREEN_INFO")
        if (surface == null) {
            Log.d(logTag, "startRawVideoRecorder failed,surface is null")
            return false
        }
        return createOrSetVirtualDisplay(mp, surface!!)
    }

    private fun startVP9VideoRecorder(mp: MediaProjection): Boolean {
        createMediaCodec()
        videoEncoder?.let {
            surface = it.createInputSurface()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                surface!!.setFrameRate(1F, FRAME_RATE_COMPATIBILITY_DEFAULT)
            }
            it.setCallback(cb)
            it.start()
            return createOrSetVirtualDisplay(mp, surface!!)
        }
        return false
    }

    // https://github.com/bk138/droidVNC-NG/blob/b79af62db5a1c08ed94e6a91464859ffed6f4e97/app/src/main/java/net/christianbeier/droidvnc_ng/MediaProjectionService.java#L250
    // Reuse virtualDisplay if it exists, to avoid media projection confirmation dialog every connection.
    private fun createOrSetVirtualDisplay(mp: MediaProjection, s: Surface): Boolean {
        return try {
            virtualDisplay?.let {
                it.resize(SCREEN_INFO.width, SCREEN_INFO.height, SCREEN_INFO.dpi)
                it.setSurface(s)
            } ?: let {
                virtualDisplay = mp.createVirtualDisplay(
                    "RustDeskVD",
                    SCREEN_INFO.width, SCREEN_INFO.height, SCREEN_INFO.dpi, VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                    s, null, null
                )
            }
            virtualDisplay != null
        } catch (error: SecurityException) {
            Log.w(logTag, "createOrSetVirtualDisplay rejected expired or reused consent", error)
            false
        } catch (error: IllegalStateException) {
            Log.w(logTag, "createOrSetVirtualDisplay rejected invalid projection state", error)
            false
        }
    }

    private val cb: MediaCodec.Callback = object : MediaCodec.Callback() {
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {}
        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {}

        override fun onOutputBufferAvailable(
            codec: MediaCodec,
            index: Int,
            info: MediaCodec.BufferInfo
        ) {
            codec.getOutputBuffer(index)?.let { buf ->
                sendVP9Thread.execute {
                    val byteArray = ByteArray(buf.limit())
                    buf.get(byteArray)
                    // sendVp9(byteArray)
                    codec.releaseOutputBuffer(index, false)
                }
            }
        }

        override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) {
            Log.e(logTag, "MediaCodec.Callback error:$e")
        }
    }

    private fun createMediaCodec() {
        Log.d(logTag, "MediaFormat.MIMETYPE_VIDEO_VP9 :$MIME_TYPE")
        videoEncoder = MediaCodec.createEncoderByType(MIME_TYPE)
        val mFormat =
            MediaFormat.createVideoFormat(MIME_TYPE, SCREEN_INFO.width, SCREEN_INFO.height)
        mFormat.setInteger(MediaFormat.KEY_BIT_RATE, VIDEO_KEY_BIT_RATE)
        mFormat.setInteger(MediaFormat.KEY_FRAME_RATE, VIDEO_KEY_FRAME_RATE)
        mFormat.setInteger(
            MediaFormat.KEY_COLOR_FORMAT,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
        )
        mFormat.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 5)
        try {
            videoEncoder!!.configure(mFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        } catch (e: Exception) {
            Log.e(logTag, "mEncoder.configure fail!")
        }
    }

    private fun initNotification() {
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationChannel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelId = "RustDesk"
            val channelName = "RustDesk Service"
            val channel = NotificationChannel(
                channelId,
                channelName, NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "RustDesk Service Channel"
            }
            channel.lightColor = Color.BLUE
            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            notificationManager.createNotificationChannel(channel)
            channelId
        } else {
            ""
        }
        notificationBuilder = NotificationCompat.Builder(this, notificationChannel)
    }

    @SuppressLint("UnspecifiedImmutableFlag")
    private fun createForegroundNotification() {
        val intent = Intent(this, VntMainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            putExtra("type", type)
        }
        val pendingIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.getActivity(this, 0, intent, FLAG_UPDATE_CURRENT or FLAG_IMMUTABLE)
        } else {
            PendingIntent.getActivity(this, 0, intent, FLAG_UPDATE_CURRENT)
        }
        val notification = notificationBuilder
            .setOngoing(true)
            .setSmallIcon(R.drawable.ic_stat_icon)
            .setDefaults(Notification.DEFAULT_ALL)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(translate(DEFAULT_NOTIFY_TEXT))
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setColor(Color.BLUE)
            .setWhen(System.currentTimeMillis())
            .build()
        startForeground(DEFAULT_NOTIFY_ID, notification)
    }

    private fun loginRequestNotification(
        clientID: Int,
        type: String,
        username: String,
        peerId: String
    ) {
        val notification = notificationBuilder
            .setOngoing(false)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setContentTitle(translate("Do you accept?"))
            .setContentText("$type:$username-$peerId")
            // .setStyle(MediaStyle().setShowActionsInCompactView(0, 1))
            // .addAction(R.drawable.check_blue, "check", genLoginRequestPendingIntent(true))
            // .addAction(R.drawable.close_red, "close", genLoginRequestPendingIntent(false))
            .build()
        notificationManager.notify(getClientNotifyID(clientID), notification)
    }

    private fun onClientAuthorizedNotification(
        clientID: Int,
        type: String,
        username: String,
        peerId: String
    ) {
        cancelNotification(clientID)
        val notification = notificationBuilder
            .setOngoing(false)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setContentTitle("$type ${translate("Established")}")
            .setContentText("$username - $peerId")
            .build()
        notificationManager.notify(getClientNotifyID(clientID), notification)
    }

    private fun voiceCallRequestNotification(
        clientID: Int,
        type: String,
        username: String,
        peerId: String
    ) {
        val notification = notificationBuilder
            .setOngoing(false)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setContentTitle(translate("Do you accept?"))
            .setContentText("$type:$username-$peerId")
            .build()
        notificationManager.notify(getClientNotifyID(clientID), notification)
    }

    private fun getClientNotifyID(clientID: Int): Int {
        return clientID + NOTIFY_ID_OFFSET
    }

    fun cancelNotification(clientID: Int) {
        notificationManager.cancel(getClientNotifyID(clientID))
    }

    @SuppressLint("UnspecifiedImmutableFlag")
    private fun genLoginRequestPendingIntent(res: Boolean): PendingIntent {
        val intent = Intent(this, MainService::class.java).apply {
            action = ACT_LOGIN_REQ_NOTIFY
            putExtra(EXT_LOGIN_REQ_NOTIFY, res)
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.getService(this, 111, intent, FLAG_IMMUTABLE)
        } else {
            PendingIntent.getService(this, 111, intent, FLAG_UPDATE_CURRENT)
        }
    }

    private fun setTextNotification(_title: String?, _text: String?) {
        val title = _title ?: DEFAULT_NOTIFY_TITLE
        val text = _text ?: translate(DEFAULT_NOTIFY_TEXT)
        val notification = notificationBuilder
            .clearActions()
            .setStyle(null)
            .setContentTitle(title)
            .setContentText(text)
            .build()
        notificationManager.notify(DEFAULT_NOTIFY_ID, notification)
    }
}
