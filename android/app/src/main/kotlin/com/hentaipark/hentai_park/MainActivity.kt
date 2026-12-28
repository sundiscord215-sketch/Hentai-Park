package com.hentaipark.hentai_park

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Display
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.pichillilorenzo.flutter_inappwebview_android.InAppWebViewFlutterPlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Native hooks used by lib/ui/platform.dart: FLAG_SECURE, volume-key paging in the reader and
 * plain system notifications (library updates) without an extra plugin, and the preferred
 * display refresh rate (many 90/120/144 Hz phones keep apps at 60 Hz unless they ask).
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var mediaRemuxer: MediaRemuxer? = null
    private var interceptVolume = false
    private var launchPayload: String? = null
    private var shareReady = false
    private var clipboardPending = false
    private val pendingShare = mutableListOf<Map<String, String>>()
    private var videoBrightness: Float? = null
    private var videoFullscreen = false
    private var videoKeepNavigationBar = false
    private var readerImmersive = false
    private val videoOrientation by lazy { VideoOrientation(this) }
    private var downloadsChannel: MethodChannel? = null
    private var videoSystemUi: VideoSystemUi? = null
    private val pendingNotificationPermission = mutableListOf<MethodChannel.Result>()

    private data class VideoSystemUi(val visibleTypes: Int, val behavior: Int, val lightNavigation: Boolean)

    /** Requested refresh rate in Hz; 0 = the highest the display offers at the current resolution. */
    private var refreshRate = 0.0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        applyRefreshRate()
    }

    override fun onPostResume() {
        super.onPostResume()
        videoOrientation.resume()
        if (videoFullscreen || readerImmersive) hideVideoSystemBars()
    }

    override fun onPause() {
        videoOrientation.pause()
        // Keep the fullscreen preference, but release the window while backgrounded.
        restoreVideoSystemBars(clear = false)
        resetVideoBrightness()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && (videoFullscreen || readerImmersive)) hideVideoSystemBars()
    }

    @Suppress("DEPRECATION")
    private fun currentDisplay(): Display? = if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay

    /** Modes with the current resolution (switching resolution would recreate surfaces). */
    private fun sameSizeModes(): List<Display.Mode> {
        if (Build.VERSION.SDK_INT < 23) return emptyList()
        val d = currentDisplay() ?: return emptyList()
        val cur = d.mode
        return d.supportedModes.filter { it.physicalWidth == cur.physicalWidth && it.physicalHeight == cur.physicalHeight }
    }

    private fun applyRefreshRate() {
        if (Build.VERSION.SDK_INT < 23) return
        val modes = sameSizeModes()
        if (modes.isEmpty()) return
        val target = if (refreshRate <= 0) modes.maxByOrNull { it.refreshRate }
        else modes.minByOrNull { Math.abs(it.refreshRate - refreshRate) }
        target ?: return
        val attrs = window.attributes
        if (attrs.preferredDisplayModeId == target.modeId && attrs.preferredRefreshRate == target.refreshRate) return
        attrs.preferredDisplayModeId = target.modeId
        attrs.preferredRefreshRate = target.refreshRate
        window.attributes = attrs
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        downloadsChannel = DownloadService.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        mediaRemuxer?.shutdown()
        mediaRemuxer = MediaRemuxer(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        launchPayload = intent?.getStringExtra(EXTRA_PAYLOAD)
        handleShare(intent)
        val webVideoProfiles = WebVideoProfiles(flutterEngine)
        val webGameProfiles = WebGameProfiles(flutterEngine)
        val browserChallengeInput = BrowserChallengeInput { id ->
            val plugin = flutterEngine.plugins.get(InAppWebViewFlutterPlugin::class.java) as? InAppWebViewFlutterPlugin
            plugin?.headlessInAppWebViewManager?.webViews?.get(id)?.flutterWebView?.webView
                ?: webVideoProfiles.challengeView(id)
                ?: webGameProfiles.challengeView(id)
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hentai_park/platform").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVoicePlayback" -> {
                        val args = call.arguments as? Map<*, *>
                        val id = args?.get("id") as? String
                        val text = args?.get("text") as? String
                        if (id.isNullOrBlank() || text.isNullOrBlank()) result.success(false)
                        else VoicePlaybackService.start(applicationContext, id, text,
                            args["play"] as? String ?: text, args["pause"] as? String ?: text, result) { action ->
                            channel?.invokeMethod("voiceControl", mapOf("id" to id, "action" to action))
                        }
                    }
                    "stopVoicePlayback" -> {
                        val id = call.arguments as? String
                        if (id != null) VoicePlaybackService.stop(applicationContext, id)
                        result.success(null)
                    }
                    "updateVoicePlayback" -> {
                        val args = call.arguments as? Map<*, *>
                        val id = args?.get("id") as? String
                        val playing = args?.get("playing") as? Boolean
                        if (id != null && playing != null) VoicePlaybackService.setPlaying(id, playing, args["available"] == true)
                        result.success(null)
                    }
                    "clickBrowserChallenge" -> browserChallengeInput.click(call.arguments as? Map<*, *>, result)
                    "readCrashDiagnostics" -> NativeCrashLog.read(applicationContext) { entries, error ->
                        runOnUiThread {
                            if (error == null) result.success(entries)
                            else result.error("NATIVE_DIAGNOSTICS", "NATIVE_DIAGNOSTICS", null)
                        }
                    }
                    "isolateWebVideo" -> {
                        try {
                            val args = call.arguments
                            val id = (args as? Map<*, *>)?.get("id") as? String ?: args as? String
                            val profile = (args as? Map<*, *>)?.get("profile") as? String
                            result.success(id != null && webVideoProfiles.isolate(id, profile))
                        } catch (_: Exception) { result.success(false) }
                    }
                    "attachWebGame" -> {
                        val args = call.arguments as? Map<*, *>
                        val id = args?.get("id") as? String
                        val key = args?.get("key") as? String
                        result.success(id != null && key != null && webGameProfiles.attach(id, key))
                    }
                    "releaseWebGame" -> {
                        try {
                            webGameProfiles.release(call.arguments as String)
                            result.success(null)
                        } catch (_: Exception) { result.error("WEB_GAME", "WEB_GAME", null) }
                    }
                    "sendWebGameKey" -> {
                        val args = call.arguments as? Map<*, *>
                        val id = args?.get("id") as? String
                        val code = args?.get("code") as? String
                        val down = args?.get("down") as? Boolean
                        val ctrl = args?.get("ctrl") == true
                        result.success(id != null && code != null && down != null && webGameProfiles.sendKey(id, code, down, ctrl))
                    }
                    "releaseWebVideo" -> {
                        try {
                            webVideoProfiles.release(call.arguments as String)
                            result.success(null)
                        } catch (_: Exception) { result.error("WEB_VIDEO", "WEB_VIDEO", null) }
                    }
                    "claimSourceEngine" -> SubscriptionJob.claim(result)
                    "scheduleSubscriptions" -> {
                        try {
                            SubscriptionJob.schedule(this, (call.arguments as Number).toInt())
                            result.success(null)
                        } catch (_: Exception) { result.error("SCHEDULE", "SCHEDULE", null) }
                    }
                    "notifyChecked" -> {
                        try { result.success(SubscriptionNotifications.send(this, call.arguments as Map<*, *>)) }
                        catch (_: Exception) { result.success(false) }
                    }
                    "appUpdateAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                    "appUpdatePermission" -> {
                        try {
                            AppInstaller(this).openPermission()
                            result.success(null)
                        } catch (_: Exception) { result.error("UPDATE_PERMISSION", "UPDATE_PERMISSION", null) }
                    }
                    "appUpdateInstall" -> {
                        try {
                            val args = call.arguments as Map<*, *>
                            result.success(AppInstaller(this).install(args["path"] as String, args["version"] as String))
                        } catch (_: Exception) { result.error("UPDATE_INSTALL", "UPDATE_INSTALL", null) }
                    }
                    "terminateSourceRenderer" -> {
                        val id = call.arguments as? String
                        val plugin = flutterEngine.plugins.get(InAppWebViewFlutterPlugin::class.java) as? InAppWebViewFlutterPlugin
                        val view = plugin?.headlessInAppWebViewManager?.webViews?.get(id)?.flutterWebView?.webView
                        val terminated = view != null &&
                            WebViewFeature.isFeatureSupported(WebViewFeature.WEB_VIEW_RENDERER_TERMINATE) &&
                            WebViewCompat.getWebViewRenderProcess(view)?.terminate() == true
                        result.success(terminated)
                    }
                    "setSecure" -> {
                        if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    "setWebViewProxy" -> WebViewProxy.apply(call.arguments, result)
                    "interceptVolume" -> {
                        interceptVolume = call.arguments == true
                        result.success(null)
                    }
                    "videoLevels" -> {
                        val override = window.attributes.screenBrightness
                        val brightness = if (override >= 0) override.toDouble() else
                            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        result.success(mapOf(
                            "brightness" to brightness.coerceIn(0.0, 1.0),
                            "volume" to audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
                        ))
                    }
                    "setVideoBrightness" -> {
                        val attrs = window.attributes
                        if (videoBrightness == null) videoBrightness = attrs.screenBrightness
                        attrs.screenBrightness = (call.arguments as Number).toFloat().coerceIn(0f, 1f)
                        window.attributes = attrs
                        result.success(null)
                    }
                    "setVideoVolume" -> {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val level = (call.arguments as Number).toDouble().coerceIn(0.0, 1.0)
                        val target = Math.round(level * audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)).toInt()
                        audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        result.success(null)
                    }
                    "resetVideoBrightness" -> {
                        resetVideoBrightness()
                        result.success(null)
                    }
                    "setVideoFullscreen" -> {
                        try {
                            val args = call.arguments as Map<*, *>
                            videoFullscreen = args["enabled"] == true
                            videoKeepNavigationBar = args["keepNavigationBar"] == true
                            if (videoFullscreen) videoOrientation.start(args["landscape"] == true)
                            else videoOrientation.stop()
                            if (videoFullscreen || readerImmersive) hideVideoSystemBars()
                            else restoreVideoSystemBars(clear = true)
                            result.success(null)
                        } catch (error: Exception) {
                            videoFullscreen = false
                            videoOrientation.stop()
                            if (!readerImmersive) runCatching { restoreVideoSystemBars(clear = true) }
                            result.error("SYSTEM_UI", error.message, null)
                        }
                    }
                    "setSystemBarsHidden" -> {
                        try {
                            readerImmersive = call.arguments == true
                            if (videoFullscreen || readerImmersive) hideVideoSystemBars()
                            else restoreVideoSystemBars(clear = true)
                            result.success(null)
                        } catch (error: Exception) {
                            readerImmersive = false
                            if (!videoFullscreen) runCatching { restoreVideoSystemBars(clear = true) }
                            result.error("SYSTEM_UI", error.message, null)
                        }
                    }
                    "notify" -> {
                        notify(call.arguments as Map<*, *>)
                        result.success(null)
                    }
                    "cancelNotification" -> {
                        manager().cancel((call.arguments as Number).toInt())
                        result.success(null)
                    }
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    "refreshRates" -> result.success(
                        sameSizeModes().map { Math.round(it.refreshRate).toInt() }.distinct().sorted()
                    )
                    "currentRefreshRate" -> result.success(currentDisplay()?.refreshRate?.toDouble() ?: 60.0)
                    "setRefreshRate" -> {
                        refreshRate = (call.arguments as? Number)?.toDouble() ?: 0.0
                        applyRefreshRate()
                        result.success(null)
                    }
                    "sharedReady" -> {
                        shareReady = true
                        if (pendingShare.isNotEmpty()) {
                            channel?.invokeMethod("sharedFiles", pendingShare.toList())
                            pendingShare.clear()
                        }
                        result.success(null)
                    }
                    "takeLaunchPayload" -> {
                        result.success(launchPayload)
                        launchPayload = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        SubscriptionJob.foreground = channel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        DownloadService.detach(downloadsChannel)
        downloadsChannel = null
        if (SubscriptionJob.foreground === channel) SubscriptionJob.foreground = null
        mediaRemuxer?.shutdown()
        mediaRemuxer = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(EXTRA_PAYLOAD)?.let { channel?.invokeMethod("notificationTap", it) }
        handleShare(intent)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || !clipboardPending) return
        clipboardPending = false
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
        val text = cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString()
        if (!text.isNullOrBlank()) {
            deliverShare(listOf(mapOf("text" to text)))
            // Back to the previous app (e.g. Telegram); the download continues in the background.
            window.decorView.postDelayed({ moveTaskToBack(true) }, 900)
        }
    }

    /** Files shared to the app (ACTION_SEND / SEND_MULTIPLE) are copied into the cache, then handed to Dart. */
    private fun handleShare(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action == ACTION_CLIPBOARD) {
            clipboardPending = true
            intent.action = null
            return
        }
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        val uris = ArrayList<android.net.Uri>()
        @Suppress("DEPRECATION")
        if (action == Intent.ACTION_SEND) {
            val one = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
            else intent.getParcelableExtra<android.net.Uri>(Intent.EXTRA_STREAM)
            if (one != null) uris.add(one)
        } else {
            val many = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, android.net.Uri::class.java)
            else intent.getParcelableArrayListExtra<android.net.Uri>(Intent.EXTRA_STREAM)
            if (many != null) uris.addAll(many)
        }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        intent.action = null
        if (uris.isEmpty()) {
            if (!text.isNullOrBlank()) deliverShare(listOf(mapOf("text" to text)))
            return
        }
        val app = applicationContext
        Thread {
            val out = mutableListOf<Map<String, String>>()
            val dir = java.io.File(app.cacheDir, "shared").apply { mkdirs() }
            uris.forEachIndexed { i, uri ->
                try {
                    var name = "shared"
                    app.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                        if (c.moveToFirst()) c.getString(0)?.let { name = it }
                    }
                    val safe = name.replace(Regex("[^\\p{L}\\p{N}._ -]"), "_")
                    val target = java.io.File(dir, "${System.currentTimeMillis()}_${i}_$safe")
                    val input = app.contentResolver.openInputStream(uri)
                    if (input != null) {
                        input.use { src -> target.outputStream().use { dst -> src.copyTo(dst) } }
                        out.add(mapOf("path" to target.absolutePath, "name" to name, "mime" to (app.contentResolver.getType(uri) ?: "")))
                    }
                } catch (_: Exception) {
                }
            }
            runOnUiThread { deliverShare(out) }
        }.start()
    }

    private fun deliverShare(list: List<Map<String, String>>) {
        if (list.isEmpty()) return
        if (shareReady && channel != null) channel?.invokeMethod("sharedFiles", list) else pendingShare.addAll(list)
    }

    private fun resetVideoBrightness() {
        val original = videoBrightness ?: return
        val attrs = window.attributes
        attrs.screenBrightness = original
        window.attributes = attrs
        videoBrightness = null
    }

    private fun hideVideoSystemBars() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        if (videoSystemUi == null) {
            val insets = ViewCompat.getRootWindowInsets(window.decorView)
            var visibleTypes = 0
            if (insets?.isVisible(WindowInsetsCompat.Type.statusBars()) != false) visibleTypes = visibleTypes or WindowInsetsCompat.Type.statusBars()
            if (insets?.isVisible(WindowInsetsCompat.Type.navigationBars()) != false) visibleTypes = visibleTypes or WindowInsetsCompat.Type.navigationBars()
            if (insets?.isVisible(WindowInsetsCompat.Type.captionBar()) == true) visibleTypes = visibleTypes or WindowInsetsCompat.Type.captionBar()
            videoSystemUi = VideoSystemUi(visibleTypes, controller.systemBarsBehavior, controller.isAppearanceLightNavigationBars)
        }
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (videoFullscreen && videoKeepNavigationBar) {
            controller.hide(WindowInsetsCompat.Type.statusBars() or WindowInsetsCompat.Type.captionBar())
            controller.isAppearanceLightNavigationBars = false
            controller.show(WindowInsetsCompat.Type.navigationBars())
        } else {
            controller.hide(WindowInsetsCompat.Type.systemBars())
        }
    }

    private fun restoreVideoSystemBars(clear: Boolean) {
        val original = videoSystemUi ?: return
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val hiddenTypes = WindowInsetsCompat.Type.systemBars() and original.visibleTypes.inv()
        controller.systemBarsBehavior = original.behavior
        controller.isAppearanceLightNavigationBars = original.lightNavigation
        if (original.visibleTypes != 0) controller.show(original.visibleTypes)
        if (hiddenTypes != 0) controller.hide(hiddenTypes)
        if (clear) videoSystemUi = null
    }

    override fun onDestroy() {
        val pending = pendingNotificationPermission.toList()
        pendingNotificationPermission.clear()
        pending.forEach { it.success(false) }
        VoicePlaybackService.stopAll(applicationContext)
        videoFullscreen = false
        readerImmersive = false
        videoOrientation.stop()
        restoreVideoSystemBars(clear = true)
        resetVideoBrightness()
        super.onDestroy()
    }

    private fun manager() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        val first = pendingNotificationPermission.isEmpty()
        pendingNotificationPermission.add(result)
        if (first) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_NOTIFICATION_PERMISSION
            )
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATION_PERMISSION) {
            val granted = Build.VERSION.SDK_INT < 33 ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            val callbacks = pendingNotificationPermission.toList()
            pendingNotificationPermission.clear()
            callbacks.forEach { it.success(granted) }
        }
    }

    private fun notify(args: Map<*, *>) {
        val id = (args["id"] as Number).toInt()
        val channelId = args["channel"] as? String ?: "library"
        if (Build.VERSION.SDK_INT >= 26) {
            val name = args["channelName"] as? String ?: "书库更新"
            val importance = if (args["ongoing"] == true) NotificationManager.IMPORTANCE_LOW else NotificationManager.IMPORTANCE_DEFAULT
            manager().createNotificationChannel(NotificationChannel(channelId, name, importance))
        }
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            (args["payload"] as? String)?.let { putExtra(EXTRA_PAYLOAD, it) }
        }
        val pending = PendingIntent.getActivity(this, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId) else Notification.Builder(this)
        builder
            .setSmallIcon(R.drawable.ic_launcher_fg)
            .setContentTitle(args["title"] as? String ?: "")
            .setContentText(args["text"] as? String ?: "")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(pending)
            .setOngoing(args["ongoing"] == true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(args["ongoing"] != true)
        val max = (args["max"] as? Number)?.toInt() ?: 0
        if (max > 0) builder.setProgress(max, (args["progress"] as? Number)?.toInt() ?: 0, false)
        (args["text"] as? String)?.let { builder.setStyle(Notification.BigTextStyle().bigText(it)) }
        manager().notify(id, builder.build())
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (interceptVolume && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) {
            channel?.invokeMethod("volumeKey", if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) 1 else -1)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        if (interceptVolume && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) return true
        val handled = super.onKeyUp(keyCode, event)
        if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            channel?.invokeMethod("mediaVolume", audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
        }
        return handled
    }

    companion object {
        const val EXTRA_PAYLOAD = "park_payload"
        const val ACTION_CLIPBOARD = "com.hentaipark.hentai_park.CLIPBOARD_DOWNLOAD"
        private const val REQUEST_NOTIFICATION_PERMISSION = 7001
    }
}
