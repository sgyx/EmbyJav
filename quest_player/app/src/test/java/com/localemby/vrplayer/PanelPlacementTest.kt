package com.localemby.vrplayer

import com.meta.spatial.core.Vector3
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 片库面板摆在哪（PanelPlacement.kt）。头显里对不对只有用户看得到，这里把几种姿势的几何关系锁住：
 * 不管抬头多少度，面板中心都只比视线低 [DROP] 度——用户 2026-11-16 报的「躺着时片库不在视线正中间」
 * 就是半躺时被当成平视、面板比视线低了二十多度。
 */
class PanelPlacementTest {
  private fun angle(a: Vector3, b: Vector3): Float =
      Math.toDegrees(acos(a.normalize().dot(b.normalize()).coerceIn(-1f, 1f).toDouble())).toFloat()

  /** 朝 +Z 看、抬头 [pitchDeg] 度、头不歪时的视线和头顶方向。 */
  private fun pitched(pitchDeg: Float): Pair<Vector3, Vector3> {
    val p = Math.toRadians(pitchDeg.toDouble())
    return Vector3(0f, sin(p).toFloat(), cos(p).toFloat()) to Vector3(0f, cos(p).toFloat(), -sin(p).toFloat())
  }

  @Test
  fun followsGazeAtEveryPitch() {
    // 10°、15°、20° 是以前出问题的那一段（不到 25° 被当成平视）
    // 95°、100°、110° 是平躺、头往后仰过了正上方
    for (pitch in listOf(-60f, -20f, 0f, 10f, 15f, 20f, 30f, 60f, 85f, 90f, 95f, 100f, 110f)) {
      val (look, headUp) = pitched(pitch)
      val (dir, up) = gazeFrame(look, headUp, DROP)
      assertEquals("抬头 $pitch° 时面板中心离视线", DROP, angle(dir, look), 0.1f)
      assertEquals("抬头 $pitch° 时面板在视线下方", DROP, angle(dir, headUp) - 90f, 0.1f)
      assertEquals("抬头 $pitch° 时面板的上和朝向垂直", 90f, angle(dir, up), 0.1f)
      assertEquals(1f, dir.length(), 0.001f)
      assertEquals(1f, up.length(), 0.001f)
    }
  }

  @Test
  fun smallHeadTiltKeepsPanelLevel() {
    // 坐着平视、头歪 10°：面板不跟着歪，「右」还是水平的
    val r = Math.toRadians(10.0)
    val headUp = Vector3(sin(r).toFloat(), cos(r).toFloat(), 0f)
    val (dir, up) = gazeFrame(Vector3(0f, 0f, 1f), headUp, DROP)
    assertEquals(0f, up.cross(dir).y, 0.001f)
  }

  @Test
  fun lyingOnSideFollowsHead() {
    // 侧躺：平视，头顶朝 +X。面板的上跟头走，不然在人眼里是横着的
    val headUp = Vector3(1f, 0f, 0f)
    val (dir, up) = gazeFrame(Vector3(0f, 0f, 1f), headUp, DROP)
    assertEquals(DROP, angle(up, headUp), 0.1f)
    assertEquals(DROP, angle(dir, Vector3(0f, 0f, 1f)), 0.1f)
  }

  @Test
  fun lyingOnBackHeadTurned() {
    // 仰面躺着、头往一边偏：视线朝上 60°，头顶方向歪 40°。面板还是在视线前，上跟头走
    val (look, levelUp) = pitched(60f)
    val right = levelUp.cross(look).normalize()
    val r = Math.toRadians(40.0)
    val headUp = levelUp * cos(r).toFloat() + right * sin(r).toFloat()
    val (dir, up) = gazeFrame(look, headUp, DROP)
    assertEquals(DROP, angle(dir, look), 0.1f)
    assertEquals(DROP, angle(up, headUp), 0.1f)
  }

  @Test
  fun straightUpUsesHeadTop() {
    // 正对天花板：世界的上在面板平面里没有分量，面板上沿朝头顶
    val headUp = Vector3(0f, 0f, -1f)
    val (dir, up) = gazeFrame(Vector3(0f, 1f, 0f), headUp, DROP)
    assertEquals(DROP, angle(dir, Vector3(0f, 1f, 0f)), 0.1f)
    assertEquals(DROP, angle(up, headUp), 0.1f)
  }

  @Test
  fun badHeadTopStillGivesUsableFrame() {
    // 头顶方向和视线重合（真实位姿不会这样）：不能算出 NaN
    val look = Vector3(0f, 0f, 1f)
    val (dir, up) = gazeFrame(look, look, DROP)
    assertTrue(!dir.x.isNaN() && !dir.y.isNaN() && !dir.z.isNaN())
    assertTrue(!up.x.isNaN() && !up.y.isNaN() && !up.z.isNaN())
    assertEquals(DROP, angle(dir, look), 0.1f)
  }

  @Test
  fun headAnglesForLog() {
    val (look, headUp) = pitched(15f)
    val (pitch, roll) = headAngles(look, headUp)
    assertEquals(15f, pitch, 0.1f)
    assertEquals(0f, roll, 0.1f)
    val (_, sideRoll) = headAngles(Vector3(0f, 0f, 1f), Vector3(1f, 0f, 0f))
    assertEquals(90f, sideRoll, 0.1f)
    // 平躺仰过头：日志里要看得出是 97° / 110°，不是折回来的 83° / 70°，也不算歪头
    val (back, backUp) = pitched(97f)
    assertEquals(97f, headAngles(back, backUp).first, 0.1f)
    val (far, farUp) = pitched(110f)
    val (farPitch, farRoll) = headAngles(far, farUp)
    assertEquals(110f, farPitch, 0.1f)
    assertEquals(0f, farRoll, 0.1f)
  }

  @Test
  fun pictureFollowsGazeLyingFlat() {
    // 平躺：抬头 60°–110°，画面的「前」要正对视线、「上」朝头顶。
    // 以前抬头角度只算到 90°：实际 97° 被折成 83°，画面摆到脚那头去，比视线低 14°；过了约 101° 画面还是倒的
    val fallback = Vector3(1f, 0f, 0f)
    for (pitch in listOf(30f, 60f, 80f, 89f, 91f, 95f, 97f, 100f, 105f, 110f)) {
      val (look, headUp) = pitched(pitch)
      val (f, tilt) = pictureGaze(look, headUp, RESET_SNAP, fallback)
      assertEquals("抬头 $pitch° 时的倾角", pitch, tilt, 0.1f)
      assertEquals("抬头 $pitch° 时的水平朝向", 0f, angle(f, Vector3(0f, 0f, 1f)), 0.1f)
      val (dir, up) = tiltFrame(f, tilt)
      assertEquals("抬头 $pitch° 时画面离视线", 0f, angle(dir, look), 0.1f)
      assertEquals("抬头 $pitch° 时画面的上离头顶", 0f, angle(up, headUp), 0.1f)
    }
  }

  @Test
  fun pictureSeatedAndLookingDown() {
    val fallback = Vector3(1f, 0f, 0f)
    // 坐着，头有几度俯仰：摆平，朝向是视线的水平方向
    val (look, headUp) = pitched(6f)
    val (f, tilt) = pictureGaze(look, headUp, RESET_SNAP, fallback)
    assertEquals(0f, tilt, 0.001f)
    assertEquals(0f, angle(f, Vector3(0f, 0f, 1f)), 0.1f)
    // 低头 40°：跟着低头，不会被当成仰过头
    val (down, downUp) = pitched(-40f)
    val (f2, tilt2) = pictureGaze(down, downUp, RESET_SNAP, fallback)
    assertEquals(-40f, tilt2, 0.1f)
    assertEquals(0f, angle(f2, Vector3(0f, 0f, 1f)), 0.1f)
  }

  @Test
  fun sideLyingIsNotPastZenith() {
    // 侧躺翻过 90°（歪头 100°）、视线略朝上 5°：头顶也朝下，但不是仰过头，倾角不能算成 175°
    val (look, levelUp) = pitched(5f)
    val right = levelUp.cross(look).normalize()
    val r = Math.toRadians(100.0)
    val headUp = levelUp * cos(r).toFloat() + right * sin(r).toFloat()
    assertTrue(headUp.y < 0f)
    val (_, tilt) = pictureGaze(look, headUp, RESET_SNAP, Vector3(1f, 0f, 0f))
    assertEquals(0f, tilt, 0.001f)
    val (pitch, roll) = headAngles(look, headUp)
    assertEquals(5f, pitch, 0.1f)
    assertEquals(100f, roll, 0.1f)
  }

  @Test
  fun userResetFollowsHalfLyingGaze() {
    // 半躺（抬头 15°、20°）时用户自己重置：画面要跟到视线（以前 25° 以内都摆平，重置多少次都在下面）
    assertEquals(15f, snapTilt(15f, RESET_SNAP), 0.001f)
    assertEquals(20f, snapTilt(20f, RESET_SNAP), 0.001f)
    // 坐着重置，头有几度俯仰：画面摆平
    assertEquals(0f, snapTilt(6f, RESET_SNAP), 0.001f)
    assertEquals(0f, snapTilt(-8f, RESET_SNAP), 0.001f)
    // 自动摆的还是 25° 以内当平视
    assertEquals(0f, snapTilt(20f, 25f), 0.001f)
    assertEquals(40f, snapTilt(40f, 25f), 0.001f)
    // 上下限：平躺仰过头的 97° 要留着，不能卡回 90°
    assertEquals(97f, snapTilt(97f, RESET_SNAP), 0.001f)
    assertEquals(TILT_MAX, snapTilt(150f, RESET_SNAP), 0.001f)
    assertEquals(TILT_MIN, snapTilt(-70f, RESET_SNAP), 0.001f)
  }

  private companion object {
    const val RESET_SNAP = 10f
    const val DROP = 5f
  }
}
