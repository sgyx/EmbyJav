package com.localemby.vrplayer

import android.content.Context

/**
 * 存在本机的观看偏好：平面屏幕的距离和大小（每台头显一份，不分片），每部片换过的投影。
 *
 * 只存这些「这台设备怎么看」的东西；观看记录照旧只在 Emby（CLAUDE.md 硬约束 1）。
 * 倍速、画面倾斜不存：倍速每次从 1.0 开始是主流习惯（和 EmbyJav 播放页一样），倾斜跟当时的姿势有关。
 */
class PlayerPrefs(context: Context) {
  private val sp = context.getSharedPreferences("player", Context.MODE_PRIVATE)

  /** 平面屏幕离眼睛多远（米）。 */
  var screenDistance: Float
    get() = sp.getFloat("screenDistance", DEFAULT_DISTANCE)
    set(v) = sp.edit().putFloat("screenDistance", v).apply()

  /** 平面屏幕多宽（米）。 */
  var screenWidth: Float
    get() = sp.getFloat("screenWidth", DEFAULT_WIDTH)
    set(v) = sp.edit().putFloat("screenWidth", v).apply()

  /**
   * VR 片的放大缩小：球面中心沿视线方向挪多少（球半径的几分之几），正数放大。
   * 球面以头为中心时怎么缩放看起来都一样大，只能把球往前（近、大）或往后（远、小）挪，Skybox / 4XVR 的「距离」也是这个效果。
   */
  var vrZoom: Float
    get() = sp.getFloat("vrZoom", 0f)
    set(v) = sp.edit().putFloat("vrZoom", v).apply()

  /** 字幕字号（sp，字幕层面板上的）。 */
  var subtitleSize: Float
    get() = sp.getFloat("subtitleSize", DEFAULT_SUBTITLE_SIZE)
    set(v) = sp.edit().putFloat("subtitleSize", v).apply()

  /** 这部片换过的投影；没换过返回 null，用 EmbyJav 按标签判断的。按番号存：多段片各段同一个投影。 */
  fun projectionOf(title: String): Projection? =
      sp.getString("projection:$title", null)?.let { name -> Projection.entries.find { it.name == name } }

  fun saveProjection(title: String, p: Projection) {
    if (title.isNotEmpty()) sp.edit().putString("projection:$title", p.name).apply()
  }

  companion object {
    const val DEFAULT_DISTANCE = 3.0f
    const val DEFAULT_WIDTH = 3.2f
    const val DEFAULT_SUBTITLE_SIZE = 34f
  }
}
