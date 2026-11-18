package com.localemby.vrplayer

import com.meta.spatial.core.Vector3
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin

/**
 * 片库面板摆在哪：照头现在的朝向算，返回「面板中心在哪个方向」和「面板的上」。
 *
 * 为什么不用 PlayerActivity 的 gaze()（抬头不到 25° 当平视）：那条规则是给画面定的（坐着看时画面要摆平）。
 * 片库用它时，半躺着视线只抬十几度，面板就按平视摆，落在视野下半截；「重置」走的是同一条规则，怎么重置都一样
 * （用户 2026-11-16 晚关灯躺床上实测：片库不在视线正中间，重置也不行）。方案里定的本来就是
 * 「叫出来摆到当前视线方向，含抬头 / 低头角度」（docs/client/quest_vr_app.md 第 5 节）。
 *
 * [look] 视线方向，[headUp] 头顶方向（都不要求是单位向量），[dropDeg] 面板中心比视线低多少度。
 */
internal fun gazeFrame(look: Vector3, headUp: Vector3, dropDeg: Float): Pair<Vector3, Vector3> {
  val l = look.normalize()
  val up = panelUp(l, headUp)
  val d = Math.toRadians(dropDeg.toDouble())
  val dir = (l * cos(d).toFloat() - up * sin(d).toFloat()).normalize()
  val dirUp = (up * cos(d).toFloat() + l * sin(d).toFloat()).normalize()
  return dir to dirUp
}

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
 * 画面用的视线：换成「水平朝向 + 上下角度」（画面只认这两个量，握持键拖、设置里的倾角改的也是它们）。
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

/** 水平朝向 [f] 往上转 [tiltDeg] 度后的「前」和「上」（超过 90° 就是仰过头，照样成立）。 */
internal fun tiltFrame(f: Vector3, tiltDeg: Float): Pair<Vector3, Vector3> {
  val t = Math.toRadians(tiltDeg.toDouble())
  val dir = (f * cos(t).toFloat() + WORLD_UP * sin(t).toFloat()).normalize()
  val up = (WORLD_UP * cos(t).toFloat() - f * sin(t).toFloat()).normalize()
  return dir to up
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

/** 视线离正上 / 正下不到约 12°（cos 78° ≈ 0.2）算「几乎垂直」。和 PlayerActivity.gaze() 用的是同一个界。 */
private const val NEAR_VERTICAL = 0.2f
