package com.localemby.vrplayer

import android.util.Log
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.util.concurrent.Executors
import org.json.JSONObject

/**
 * 向 Emby 报告播放进度，规则照抄客户端（client/lib/emby/emby_client.dart 的 _progressBody、
 * client/lib/player/playback_session.dart）：Playing → 定时 Progress → Stopped。
 * 这是自己做播放器的主要理由：DeoVR 等不回报进度，Infuse 接不上（CLAUDE.md 硬约束 1）。
 *
 * - 时间单位是 tick（1 tick = 100 纳秒 = 毫秒 × 10000）。单位错了不报错，只表现为 Infuse 续播位置离谱。
 * - 直连，不走代理（硬约束 5）。
 * - Stopped 只报一次：漏报 Emby 会一直显示「正在播放」，重复报没意义。
 * - 都在后台单线程里按顺序发，不卡画面，也保证 Playing 一定在 Stopped 前面。
 */
class EmbyReporter(private val req: PlayRequest) {
  private val io = Executors.newSingleThreadExecutor()
  private var current: PlayRequest.Segment? = null

  /** 和 EmbyJav 用不同的 Client 名、设备 ID：Emby 后台能分清是哪个在播，两边的会话也不会互相顶掉。 */
  private val auth =
      "Emby UserId=\"${req.userId}\", Client=\"EmbyJav VR\", Device=\"Quest\", " +
          "DeviceId=\"${req.deviceId}-vr\", Version=\"0.1\", Token=\"${req.token}\""

  fun start(seg: PlayRequest.Segment, positionMs: Long) {
    current = seg
    post("/Sessions/Playing", body(seg, positionMs, paused = false, event = null))
  }

  fun progress(positionMs: Long, paused: Boolean, event: String = "timeupdate") {
    val seg = current ?: return
    post("/Sessions/Playing/Progress", body(seg, positionMs, paused, event))
  }

  fun stop(positionMs: Long) {
    val seg = current ?: return
    current = null
    post("/Sessions/Playing/Stopped", body(seg, positionMs, paused = false, event = null))
  }

  /** 退出前等已经排队的上报发完（最多几秒），不然 Stopped 可能还没发出去进程就没了。 */
  fun flush(timeoutMs: Long = 3000) {
    io.shutdown()
    io.awaitTermination(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)
  }

  private fun body(seg: PlayRequest.Segment, positionMs: Long, paused: Boolean, event: String?) =
      JSONObject().apply {
        put("ItemId", seg.itemId)
        put("MediaSourceId", seg.mediaSourceId)
        put("PlaySessionId", seg.playSessionId)
        put("PositionTicks", positionMs * 10_000)
        put("IsPaused", paused)
        put("CanSeek", true)
        put("PlayMethod", "DirectStream")
        if (event != null) put("EventName", event)
      }

  private fun post(path: String, body: JSONObject) {
    if (io.isShutdown) return
    io.execute {
      try {
        val conn = URL("${req.server}/emby$path").openConnection(Proxy.NO_PROXY) as HttpURLConnection
        conn.requestMethod = "POST"
        conn.connectTimeout = 10_000
        conn.readTimeout = 10_000
        conn.doOutput = true
        conn.setRequestProperty("X-Emby-Authorization", auth)
        conn.setRequestProperty("X-Emby-Token", req.token)
        conn.setRequestProperty("Content-Type", "application/json")
        conn.outputStream.use { it.write(body.toString().toByteArray()) }
        val code = conn.responseCode
        conn.disconnect()
        // 不打印地址和令牌，只记路径和结果
        Log.i(TAG, "$path → $code（位置 ${body.getLong("PositionTicks") / 10_000_000} 秒）")
      } catch (e: Exception) {
        // 上报失败不影响播放；Emby 那边最多少一次进度
        Log.w(TAG, "$path 失败：${e.javaClass.simpleName}")
      }
    }
  }

  companion object {
    private const val TAG = "EmbyReporter"
  }
}
