package com.localemby.vrplayer

import android.net.Uri
import android.util.Base64
import org.json.JSONObject

/**
 * EmbyJav 交过来的「播什么」。格式由 client/lib/player/vr_handoff.dart 的 playInVrPlayer 生成：
 * `embyjavvr://play?d=<base64url(JSON)>`。用 JSON 而不是一堆查询参数：多段片有好几段，每段五六个字段。
 *
 * 里面带着 Emby 令牌：只在本机两个 App 之间传，不写日志。
 */
data class PlayRequest(
    val server: String,
    val token: String,
    val userId: String,
    val deviceId: String,
    val title: String,
    val projection: Projection,
    val segments: List<Segment>,
    val startIndex: Int,
    val startTicks: Long,
) {
  /** 一段：直传地址 + 上报进度要的三个 ID（和 EmbyClient 的 PlaybackTicket 对应）。 */
  data class Segment(
      val itemId: String,
      val mediaSourceId: String,
      val playSessionId: String,
      val url: String,
      val runTimeTicks: Long,
      val width: Int,
      val height: Int,
      val subtitles: List<Subtitle> = emptyList(),
  )

  /** 外挂字幕（同名 .srt 这类）。地址是 Emby 的字幕流，扩展名就是格式。 */
  data class Subtitle(val url: String, val label: String, val language: String, val chinese: Boolean)

  companion object {
    fun parse(uri: Uri?): PlayRequest? {
      val d = uri?.getQueryParameter("d") ?: return null
      val j = JSONObject(String(Base64.decode(d, Base64.URL_SAFE or Base64.NO_WRAP), Charsets.UTF_8))
      val segs = j.getJSONArray("segments")
      return PlayRequest(
          server = j.getString("server").trimEnd('/'),
          token = j.getString("token"),
          userId = j.optString("userId"),
          deviceId = j.getString("deviceId"),
          title = j.optString("title"),
          projection = Projection.from(j.optString("projection")),
          segments =
              List(segs.length()) { i ->
                val s = segs.getJSONObject(i)
                Segment(
                    itemId = s.getString("itemId"),
                    mediaSourceId = s.getString("mediaSourceId"),
                    playSessionId = s.getString("playSessionId"),
                    url = s.getString("url"),
                    runTimeTicks = s.optLong("runTimeTicks"),
                    width = s.optInt("width"),
                    height = s.optInt("height"),
                    subtitles = parseSubtitles(s),
                )
              },
          startIndex = j.optInt("startIndex"),
          startTicks = j.optLong("startTicks"),
      )
    }

    /** 旧版 EmbyJav 交过来的没有 subtitles 字段，当作没有外挂字幕。 */
    private fun parseSubtitles(seg: JSONObject): List<Subtitle> {
      val arr = seg.optJSONArray("subtitles") ?: return emptyList()
      return List(arr.length()) { i ->
        val s = arr.getJSONObject(i)
        Subtitle(
            url = s.getString("url"),
            label = s.optString("label"),
            language = s.optString("language"),
            chinese = s.optBoolean("chinese"),
        )
      }
    }
  }
}

/** 投影。和 client/lib/player/vr_handoff.dart 的 VrProjection 一一对应（按名字传）。 */
enum class Projection(val label: String) {
  Dome180Sbs("180° 左右"),
  Dome180Tb("180° 上下"),
  Sphere360Sbs("360° 左右"),
  Sphere360Tb("360° 上下"),
  Flat("平面");

  val is360: Boolean
    get() = this == Sphere360Sbs || this == Sphere360Tb

  val topBottom: Boolean
    get() = this == Dome180Tb || this == Sphere360Tb

  companion object {
    /** 格式卡片上「VR 180° / 360°」×「3D 左右 / 上下」拼出投影。 */
    fun of(degrees: Int, topBottom: Boolean): Projection =
        when {
          degrees == 360 && topBottom -> Sphere360Tb
          degrees == 360 -> Sphere360Sbs
          topBottom -> Dome180Tb
          else -> Dome180Sbs
        }

    fun from(name: String): Projection =
        when (name) {
          "dome180Tb" -> Dome180Tb
          "sphere360Sbs" -> Sphere360Sbs
          "sphere360Tb" -> Sphere360Tb
          "flat" -> Flat
          else -> Dome180Sbs // 片库里绝大多数 VR 片是 180° 左右
        }
  }
}
