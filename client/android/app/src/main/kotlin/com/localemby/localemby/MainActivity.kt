package com.localemby.localemby

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 给 Dart 用的几个系统能力（lib/platform.dart）：
 * 认出是不是 Quest、查某个播放器装没装、带标志位唤起别的应用（EmbyJav VR / 4XVR / Skybox）、播放页滑动调亮度。
 * 不引第三方插件：只要这几件事，自己写比多一个依赖好维护。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "embyjav/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "deviceInfo" -> result.success(
                        mapOf(
                            "manufacturer" to Build.MANUFACTURER,
                            "model" to Build.MODEL,
                            "device" to Build.DEVICE,
                        )
                    )
                    "isInstalled" -> result.success(isInstalled(call.argument<String>("package")!!))
                    "launch" -> {
                        try {
                            launch(
                                call.argument<String>("url")!!,
                                call.argument<String>("package"),
                                call.argument<String>("type"),
                                call.argument<Boolean>("clearTask") ?: false,
                            )
                            result.success(true)
                        } catch (e: ActivityNotFoundException) {
                            result.success(false)
                        }
                    }
                    "brightness" -> result.success(brightness().toDouble())
                    "setBrightness" -> {
                        setBrightness(call.argument<Double>("value"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isInstalled(pkg: String): Boolean = try {
        if (Build.VERSION.SDK_INT >= 33) {
            packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(pkg, 0)
        }
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** 当前窗口亮度 0–1。没单独设过时读系统亮度（0–255，有的机型更大，取到的只是近似）。 */
    private fun brightness(): Float {
        val own = window.attributes.screenBrightness
        if (own >= 0) return own
        val system = try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
        } catch (e: Settings.SettingNotFoundException) {
            0.5f
        }
        return system.coerceIn(0f, 1f)
    }

    /**
     * 只改本窗口的亮度，不改系统设置（不用申请 WRITE_SETTINGS），离开播放页传 null 还给系统。
     * 下限留一点：调到 0 有的机型直接黑屏，看起来像死机。
     */
    private fun setBrightness(value: Double?) {
        val attrs = window.attributes
        attrs.screenBrightness = value?.toFloat()?.coerceIn(0.01f, 1f)
            ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        window.attributes = attrs
    }

    private fun launch(url: String, pkg: String?, type: String?, clearTask: Boolean) {
        val intent = Intent(Intent.ACTION_VIEW)
        val uri = Uri.parse(url)
        if (type != null) intent.setDataAndType(uri, type) else intent.data = uri
        if (pkg != null) intent.setPackage(pkg)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        // 当初给 DeoVR 用的（运行中不响应新的跳转，Quest 实测）；DeoVR 不用了，现在没人传 clearTask，留着这个开关
        if (clearTask) intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK)
        startActivity(intent)
    }
}
