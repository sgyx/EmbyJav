package com.localemby.vrplayer

import com.meta.spatial.core.Pose
import com.meta.spatial.core.Vector3
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin

/**
 * 片库以及手动重置的播放画面都以视线为中心，避免俯仰阈值或固定下移让画面落到眼前下方。
 * [look] 是视线方向，[headUp] 是头顶方向。
 */
internal fun gazeFrame(look: Vector3, headUp: Vector3): Pair<Vector3, Vector3> {
  val l = look.normalize()
  return l to panelUp(l, headUp)
}

/** 3DoF 时平移可以为零，判断位姿能否用于投影时只排除非有限数和无效旋转。 */
internal fun Pose.isUsableHeadPose(): Boolean =
    t.x.isFinite() && t.y.isFinite() && t.z.isFinite() && q.norm().let { it.isFinite() && it > 0.001f }

/** SDK 初值和 3DoF 的中性位姿可能相同，首次摆放时才需要等待额外的帧。 */
internal fun Pose.isNeutralHeadPose(): Boolean =
    t.x == 0f && t.y == 0f && t.z == 0f && abs(q.w) == 1f && q.x == 0f && q.y == 0f && q.z == 0f

/**
 * 面板的「上」。头基本是正的（歪头不到 [ROLL_LEVEL_DEG]）时用世界的上，面板不跟着歪头晃；
 * 侧躺（头横过来）时跟头走，不然面板在人眼里是横着的。
 * 几乎正对天花板 / 地板时「世界的上」在面板平面里没有分量，方向会乱跳，也跟头走（头顶朝哪，面板上沿就朝哪）。
 */
private fun panelUp(look: Vector3, headUp: Vector3): Vector3 {
  val level = WORLD_UP - look * look.y
  // 头顶方向里和视线垂直的那部分（位姿给的本来就垂直，这里只防误差）
  val across = headUp - look * headUp.dot(look)
  val nearVertical = level.length() < NEAR_VERTICAL
  // 头顶方向读不出来（不该发生）：能用世界的上就用，免得算出一堆 NaN 把面板摆没了
  if (across.length() < 0.001f) return if (nearVertical) Vector3(0f, 0f, 1f) else level.normalize()
  val head = across.normalize()
  if (nearVertical) return head
  val levelUp = level.normalize()
  return if (angleDeg(head, levelUp) < ROLL_LEVEL_DEG) levelUp else head
}

/**
 * 抬头角度、歪头角度（度），只用来打日志对照：下次再不居中，看日志就知道当时头是什么姿势。
 * 抬头角度能超过 90°（平躺、头往后仰过了正上方，见 [truePitch]）。
 */
internal fun headAngles(look: Vector3, headUp: Vector3): Pair<Float, Float> {
  val l = look.normalize()
  val pitch = truePitch(l, headUp)
  val level = WORLD_UP - l * l.y
  val across = headUp - l * headUp.dot(l)
  if (level.length() < NEAR_VERTICAL || across.length() < 0.001f) return pitch to 0f
  val roll = angleDeg(across.normalize(), level.normalize())
  // 仰过头以后「世界的上」在视线里是朝脚那头的，头顶正好反过来，不算歪头
  return pitch to if (pitch > 90f) 180f - roll else roll
}

/**
 * 抬头角度，能超过 90°。只看视线的高低（asin）最多算到 90°：平躺、头稍微往后仰过正上方（比如实际 97°）时
 * 会被折回成 83°，画面和面板就摆到脚那头去了，偏下的量是仰过头角度的两倍——用户 2026-11-17 说关灯时基本平躺，
 * 片库重置后偏下，这是照旧代码算出来的一种原因（没在头显里核实）。
 *
 * 怎么认「仰过头」：视线朝上、头顶朝下，而且视线的水平方向和头顶的水平方向是同一边（都朝床头）。
 * 侧躺翻过 90° 时头顶也朝下，但那时头顶的水平方向和视线是垂直的，不算。[look] 要是单位向量。
 */
private fun truePitch(look: Vector3, headUp: Vector3): Float {
  val base = Math.toDegrees(asin(look.y.coerceIn(-1f, 1f).toDouble())).toFloat()
  if (look.y <= 0f || headUp.y >= 0f) return base
  val flatLook = Vector3(look.x, 0f, look.z)
  val flatUp = Vector3(headUp.x, 0f, headUp.z)
  val sameSide =
      flatLook.length() < NEAR_VERTICAL ||
          (flatUp.length() > 0.001f && flatLook.normalize().dot(flatUp.normalize()) > 0.5f)
  return if (sameSide) 180f - base else base
}

/**
 * 自动摆放时才把视线换成「水平朝向 + 上下角度」，避免刚点完卡片就把几度低头当作观看姿势。
 * 上下角度不到 [snapDeg] 当作 0（见 [snapTilt]）。水平朝向是「坐起来时脸朝的方向」：平视时就是视线的水平方向；
 * 几乎正对天花板、或者仰过头时，视线的水平分量太小或者反过来了，改用头顶方向反推（头顶朝北、看天花板，画面上沿就朝北）。
 * 都读不出来时用 [fallback]（上一次的朝向）。
 */
internal fun pictureGaze(look: Vector3, headUp: Vector3, snapDeg: Float, fallback: Vector3): Pair<Vector3, Float> {
  val l = look.normalize()
  val pitch = truePitch(l, headUp)
  val flatLook = Vector3(l.x, 0f, l.z)
  // 抬头时头顶朝后（床头），反过来才是脚那头；低头时头顶朝前
  val fromHeadTop = Vector3(headUp.x, 0f, headUp.z) * (if (pitch > 0f) -1f else 1f)
  val f =
      when {
        pitch <= 90f && flatLook.length() > NEAR_VERTICAL -> flatLook.normalize()
        fromHeadTop.length() > 0.01f -> fromHeadTop.normalize()
        else -> fallback
      }
  return f to snapTilt(pitch, snapDeg)
}

/** 围绕画面自己的水平轴调倾角，侧躺居中后微调也沿着画面的上下方向。 */
internal fun tiltFrame(forward: Vector3, tiltDeg: Float, up: Vector3 = WORLD_UP): Pair<Vector3, Vector3> {
  val t = Math.toRadians(tiltDeg.toDouble())
  val c = cos(t).toFloat()
  val s = sin(t).toFloat()
  return (forward * c + up * s).normalize() to (up * c - forward * s).normalize()
}

/**
 * 画面的上下角度：抬头 / 低头 [pitchDeg] 不到 [snapDeg] 时摆平（返回 0），超过就跟视线。
 * 画面和面板不一样，不能抬头多少就跟多少：坐着看时头总有几度俯仰，照着摆 VR 片的地平线就是斜的。
 * 范围见 [TILT_MIN]、[TILT_MAX]。
 */
internal fun snapTilt(pitchDeg: Float, snapDeg: Float): Float =
    if (abs(pitchDeg) > snapDeg) pitchDeg.coerceIn(TILT_MIN, TILT_MAX) else 0f

/** 画面上下角度的下限：再低就是看地板，不是在看片。 */
internal const val TILT_MIN = -45f

/**
 * 画面上下角度的上限。以前是 90°（正对天花板）：平躺不垫枕头时头会往后仰过正上方，卡在 90° 画面就差一截。
 * 120° 是留的余量，没在头显里量过平躺时实际仰多少。
 */
internal const val TILT_MAX = 120f

private fun angleDeg(a: Vector3, b: Vector3): Float =
    Math.toDegrees(acos(a.dot(b).coerceIn(-1f, 1f).toDouble())).toFloat()

private val WORLD_UP = Vector3(0f, 1f, 0f)

/** 歪头不到这么多度当作头是正的。坐着看时头会自然歪几度，侧躺至少歪 40–50°。 */
private const val ROLL_LEVEL_DEG = 20f

/** 视线离正上 / 正下不到约 12°（cos 78° ≈ 0.2）时，水平投影过小，改用头顶方向。 */
private const val NEAR_VERTICAL = 0.2f

/**
 * 两次采样之间头的位姿是不是「跳」了：转得比人头快（[JUMP_DEG_PER_SEC]，且至少 [JUMP_MIN_DEG]），或者一下挪了
 * [JUMP_MIN_METERS] 以上。人自己转头、躺下都到不了这个速度，跳了只能是系统换了坐标系（长按 Meta 键重置的那一下）。
 * 为什么要认这个：`onRecenter` 回调时系统可能还没换完坐标系，读到的还是旧坐标系里的头，照它摆的界面在新坐标系里
 * 就偏了；换完那一帧位姿会突变，看到突变再按新位姿摆一次。朝向和头顶都比：平躺看天花板时系统只转水平朝向，
 * 视线几乎不动，变的是头顶方向。
 */
internal fun poseJumped(before: Pose, after: Pose, elapsedMs: Long): Boolean {
  val deg = maxOf(angleDeg(before.forward(), after.forward()), angleDeg(before.up(), after.up()))
  val sec = (elapsedMs.coerceAtLeast(1L)) / 1000f
  if (deg >= JUMP_MIN_DEG && deg / sec >= JUMP_DEG_PER_SEC) return true
  return (after.t - before.t).length() >= JUMP_MIN_METERS
}

/** 人转头很少超过每秒 400°；取 900° 留足余量，免得猛一转头被当成重置。 */
private const val JUMP_DEG_PER_SEC = 900f
private const val JUMP_MIN_DEG = 8f
/** 两帧之间（几十毫秒）头不可能自己挪 25 厘米。 */
private const val JUMP_MIN_METERS = 0.25f
