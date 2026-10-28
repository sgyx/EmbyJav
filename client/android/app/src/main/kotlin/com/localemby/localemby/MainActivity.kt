package com.localemby.localemby

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 给 Dart 用的几个系统能力（lib/platform.dart）：
 * 认出是不是 Quest、查某个播放器装没装、带标志位唤起别的应用（DeoVR / Skybox）。
 * 不引第三方插件：只要这三件事，自己写比多一个依赖好维护。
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

    private fun launch(url: String, pkg: String?, type: String?, clearTask: Boolean) {
        val intent = Intent(Intent.ACTION_VIEW)
        val uri = Uri.parse(url)
        if (type != null) intent.setDataAndType(uri, type) else intent.data = uri
        if (pkg != null) intent.setPackage(pkg)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        // DeoVR 运行中不响应新的 deovr:// 跳转（Quest 实测）。清掉它的任务栈，让它重新启动并读新的 JSON
        if (clearTask) intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TASK)
        startActivity(intent)
    }
}
