package com.localemby.vrplayer

import com.meta.spatial.core.Pose
import com.meta.spatial.core.Quaternion
import com.meta.spatial.core.Vector3
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 回归固定下移和俯仰阈值造成的偏差。关闭位置追踪时，原点上的旋转也必须能用于摆放。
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
    for (pitch in listOf(-60f, -20f, -8f, 0f, 6f, 10f, 15f, 20f, 30f, 60f, 85f, 90f, 95f, 100f, 110f, 130f)) {
      val (look, headUp) = pitched(pitch)
      val (dir, up) = gazeFrame(look, headUp)
      val anchor = Pose(Vector3(0f), Quaternion.lookRotation(dir, up))
      val (pictureDir, _) = tiltFrame(anchor.forward(), 0f, anchor.up())
      assertEquals("抬头 $pitch° 时面板中心离视线", 0f, angle(dir, look), 0.1f)
      assertEquals("抬头 $pitch° 时播放画面中心离视线", 0f, angle(pictureDir, look), 0.1f)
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
    val (dir, up) = gazeFrame(Vector3(0f, 0f, 1f), headUp)
    assertEquals(0f, up.cross(dir).y, 0.001f)
  }

  @Test
  fun lyingOnSideFollowsHead() {
    // 侧躺：平视，头顶朝 +X。面板的上跟头走，不然在人眼里是横着的
    val headUp = Vector3(1f, 0f, 0f)
    val (dir, up) = gazeFrame(Vector3(0f, 0f, 1f), headUp)
    assertEquals(0f, angle(up, headUp), 0.1f)
    assertEquals(0f, angle(dir, Vector3(0f, 0f, 1f)), 0.1f)
    val (toBar, _) = tiltFrame(dir, -12f, up)
    assertEquals(12f, angle(toBar, dir), 0.1f)
    assertTrue(toBar.dot(headUp) < 0f)
  }

  @Test
  fun lyingOnBackHeadTurned() {
    // 仰面躺着、头往一边偏：视线朝上 60°，头顶方向歪 40°。面板还是在视线前，上跟头走
    val (look, levelUp) = pitched(60f)
    val right = levelUp.cross(look).normalize()
    val r = Math.toRadians(40.0)
    val headUp = levelUp * cos(r).toFloat() + right * sin(r).toFloat()
    val (dir, up) = gazeFrame(look, headUp)
    assertEquals(0f, angle(dir, look), 0.1f)
    assertEquals(0f, angle(up, headUp), 0.1f)
  }

  @Test
  fun straightUpUsesHeadTop() {
    // 正对天花板：世界的上在面板平面里没有分量，面板上沿朝头顶
    val headUp = Vector3(0f, 0f, -1f)
    val (dir, up) = gazeFrame(Vector3(0f, 1f, 0f), headUp)
    assertEquals(0f, angle(dir, Vector3(0f, 1f, 0f)), 0.1f)
    assertEquals(0f, angle(up, headUp), 0.1f)
  }

  @Test
  fun badHeadTopStillGivesUsableFrame() {
    // 头顶方向和视线重合（真实位姿不会这样）：不能算出 NaN
    val look = Vector3(0f, 0f, 1f)
    val (dir, up) = gazeFrame(look, look)
    assertTrue(!dir.x.isNaN() && !dir.y.isNaN() && !dir.z.isNaN())
    assertTrue(!up.x.isNaN() && !up.y.isNaN() && !up.z.isNaN())
    assertEquals(0f, angle(dir, look), 0.1f)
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
      val (f, tilt) = pictureGaze(look, headUp, AUTO_SNAP, fallback)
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
    val (f, tilt) = pictureGaze(look, headUp, AUTO_SNAP, fallback)
    assertEquals(0f, tilt, 0.001f)
    assertEquals(0f, angle(f, Vector3(0f, 0f, 1f)), 0.1f)
    // 低头 40°：跟着低头，不会被当成仰过头
    val (down, downUp) = pitched(-40f)
    val (f2, tilt2) = pictureGaze(down, downUp, AUTO_SNAP, fallback)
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
    val (_, tilt) = pictureGaze(look, headUp, AUTO_SNAP, Vector3(1f, 0f, 0f))
    assertEquals(0f, tilt, 0.001f)
    val (pitch, roll) = headAngles(look, headUp)
    assertEquals(5f, pitch, 0.1f)
    assertEquals(100f, roll, 0.1f)
  }

  @Test
  fun automaticPlacementStillLevelsSmallPitchAndLimitsTilt() {
    assertEquals(0f, snapTilt(20f, AUTO_SNAP), 0.001f)
    assertEquals(40f, snapTilt(40f, AUTO_SNAP), 0.001f)
    assertEquals(97f, snapTilt(97f, AUTO_SNAP), 0.001f)
    assertEquals(TILT_MAX, snapTilt(150f, AUTO_SNAP), 0.001f)
    assertEquals(TILT_MIN, snapTilt(-70f, AUTO_SNAP), 0.001f)
  }

  @Test
  fun threeDofPoseCanHaveZeroTranslation() {
    val origin = Pose()
    assertTrue(origin.isUsableHeadPose())
    assertTrue(origin.isNeutralHeadPose())
    val (look, up) = pitched(90f)
    val lyingDown = Pose(Vector3(0f), Quaternion.lookRotation(look, up))
    assertTrue(lyingDown.isUsableHeadPose())
    assertFalse(lyingDown.isNeutralHeadPose())
    assertFalse(Pose(Vector3(Float.NaN), Quaternion()).isUsableHeadPose())
    assertFalse(Pose(Vector3(0f), Quaternion(0f, 0f, 0f, 0f)).isUsableHeadPose())
  }

  /** 长按 Meta 键换坐标系会让位姿突变；人自己转头、躺下不算。 */
  @Test
  fun spaceChangeIsAJumpButHeadTurnsAreNot() {
    val (look, up) = pitched(88f)
    val lying = Pose(Vector3(0f, 1.2f, 0f), Quaternion.lookRotation(look, up))
    // 平躺时系统只转水平朝向：视线几乎不动，头顶方向转了 90°
    val yawed = Pose(lying.t, (Quaternion(0f, 90f, 0f) * lying.q).normalize())
    assertTrue(poseJumped(lying, yawed, 16))
    // 系统把坐标原点挪到头下面：位置一下差半米
    assertTrue(poseJumped(lying, Pose(Vector3(0.5f, 1.2f, 0f), lying.q), 16))
    // 转头每秒 300°：一帧 5°，不算
    val (look2, up2) = pitched(83f)
    assertFalse(poseJumped(lying, Pose(lying.t, Quaternion.lookRotation(look2, up2)), 16))
    // 卡了 200 毫秒，这期间转了 40°（每秒 200°），也不算
    val (look3, up3) = pitched(48f)
    assertFalse(poseJumped(lying, Pose(lying.t, Quaternion.lookRotation(look3, up3)), 200))
    // 3DoF 的颈部模型：头转动时位置挪几厘米，不算
    assertFalse(poseJumped(lying, Pose(Vector3(0f, 1.25f, 0.03f), lying.q), 16))
  }

  private companion object {
    const val AUTO_SNAP = 25f
  }
}
