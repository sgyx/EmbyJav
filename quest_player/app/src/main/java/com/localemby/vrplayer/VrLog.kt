package com.localemby.vrplayer

import android.content.Context
import android.util.Log
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * 日志同时写进 logcat 和头显上的文件。为什么要文件：Quest 的 logcat 缓冲只留几十分钟，用户夜里关灯实测、第二天早上
 * 再连电脑时早就冲掉了（2026-11-28 就是这样，重置偏下的那次一行都没留下）。文件在
 * `/sdcard/Android/data/com.localemby.vrplayer/files/vr_log.txt`，不用 root 就能 `adb pull`。
 * 只记摆放、系统事件、播放状态这类，不记令牌、服务器地址（调用方保证）。
 */
internal object VrLog {
  private const val TAG = "EmbyJavVr"
  /** 超过这么大就把旧的挪成 vr_log.1.txt，只留两份：够装好几个晚上的摆放日志，又不会无限长。 */
  private const val MAX_BYTES = 1_000_000L

  private val writer = Executors.newSingleThreadExecutor()
  private val stamp = SimpleDateFormat("MM-dd HH:mm:ss.SSS", Locale.US)
  @Volatile private var file: File? = null

  fun init(context: Context) {
    file = context.getExternalFilesDir(null)?.let { File(it, "vr_log.txt") }
    i("—— 启动 ——")
  }

  fun i(msg: String) {
    Log.i(TAG, msg)
    append("I", msg)
  }

  fun w(msg: String, error: Throwable? = null) {
    if (error != null) Log.w(TAG, msg, error) else Log.w(TAG, msg)
    append("W", if (error != null) "$msg：${error.javaClass.simpleName}" else msg)
  }

  private fun append(level: String, msg: String) {
    val f = file ?: return
    val line = "${stamp.format(Date())} $level $msg\n"
    writer.execute {
      try {
        if (f.length() > MAX_BYTES) f.renameTo(File(f.parentFile, "vr_log.1.txt"))
        f.appendText(line)
      } catch (_: Exception) {
        // 写不进文件不影响播放，logcat 里还有
      }
    }
  }
}
