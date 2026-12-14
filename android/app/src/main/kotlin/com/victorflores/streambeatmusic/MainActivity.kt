package com.victorflores.streambeatmusic

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Lee las cookies que dejo el inicio de sesion en la vista web,
        // incluidas las HttpOnly que JavaScript no ve.
        MethodChannel(messenger, "streambeat/web_cookies").setMethodCallHandler { call, result ->
            val domain = call.arguments as? String
            if (call.method != "cookieHeader" || domain == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(CookieManager.getInstance().getCookie("https://$domain") ?: "")
        }
        // Le dice a Flutter si corre en un televisor (Android TV / Google TV)
        // para que dibuje el shell 16:9 navegable con el control remoto.
        MethodChannel(messenger, "streambeat/device").setMethodCallHandler { call, result ->
            if (call.method != "isTelevision") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(isTelevision())
        }
        SongRecognitionChannel(messenger)
    }

    private fun isTelevision(): Boolean {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        if (uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) return true
        return packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
