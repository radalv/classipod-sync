package com.adeeteya.classipod

import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Audio service needs its own activity; this adds the PC sync channel to it.
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // PC sync: Android's id for this app on this phone. It stays the
        // same across reinstalls, so the PC recognises the phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "classipod/pc_sync")
            .setMethodCallHandler { call, result ->
                if (call.method == "phoneId") {
                    result.success(
                        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
                    )
                } else {
                    result.notImplemented()
                }
            }
    }

    // Screen: some phones (Honor) dim for a long part of the screen timeout,
    // e.g. 5 of 10 minutes. While the app is in use, keep the screen fully
    // bright until the phone's own timeout has passed since the last touch or
    // key, then let the phone turn the screen off as usual.

    private val screenHandler = Handler(Looper.getMainLooper())
    private var keepingOn = false
    private val releaseScreen = Runnable {
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        keepingOn = false
    }

    private fun userActive() {
        if (!keepingOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            keepingOn = true
        }
        screenHandler.removeCallbacks(releaseScreen)
        val timeout = try {
            Settings.System.getLong(contentResolver, Settings.System.SCREEN_OFF_TIMEOUT)
        } catch (_: Settings.SettingNotFoundException) {
            60_000L
        }
        // "Never" is a huge number: then just stay on, like the phone would.
        if (timeout in 1 until 24L * 60 * 60 * 1000) {
            screenHandler.postDelayed(releaseScreen, timeout)
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        userActive()
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        userActive()
        return super.dispatchKeyEvent(event)
    }

    override fun onResume() {
        super.onResume()
        userActive()
    }

    override fun onPause() {
        screenHandler.removeCallbacks(releaseScreen)
        releaseScreen.run()
        super.onPause()
    }
}
