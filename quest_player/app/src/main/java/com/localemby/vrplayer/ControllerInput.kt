package com.localemby.vrplayer

import android.os.SystemClock
import com.meta.spatial.core.Entity
import com.meta.spatial.core.Query
import com.meta.spatial.core.SystemBase
import com.meta.spatial.core.Vector3
import com.meta.spatial.runtime.ButtonBits
import com.meta.spatial.toolkit.Controller
import com.meta.spatial.toolkit.Transform
import kotlin.math.asin
import kotlin.math.atan2

/** 手柄能触发的操作。扳机单独走 `onTrigger`（要带上射线指着什么）。 */
enum class PadAction { PlayPause, Back, SeekBack, SeekForward, PrevSegment, NextSegment, Library }

/**
 * 摇杆上下的无级缩放：按住期间每帧报一次「这一帧按住了多少秒」（往上为正），松手报结束。
 * 一下一档的话看起来一顿一顿的，Skybox / 4XVR 都是按住连续变（用户 2026-10-29）。
 */
interface PadZoom {
  fun zoom(seconds: Float)

  fun zoomEnd()
}

/** 拖画面：开始、每帧转了多少度（水平、上下）、结束。 */
interface PadDrag {
  fun dragStart()

  fun drag(yawDeg: Float, pitchDeg: Float)

  fun dragEnd()
}

/**
 * 每帧读一次手柄，翻译成播放操作。键位照 4XVR（它安装包里的操作引导和设置项，2026-10-29 看的）：
 * 扳机叫出 / 收起面板（面板上是点按钮），A 暂停继续，X 开关片库，B / Y 返回，握持键按住移动手柄拖画面（握持 + 摇杆左右换段），
 * 摇杆前后：放大缩小（平面片、VR 片都是，Skybox 一样）。
 * 不做 4XVR 的「按下摇杆重置缩放」：Quest 上摇杆推到底会同时报「按下」（2026-10-29 日志：每次 StickUp 后
 * 20 毫秒左右跟一个摇杆按下），一推就被重置回去，看起来是放大闪一下。恢复大小用设置卡片里的「重置」。
 * 摇杆左右快退快进是我们加的（4XVR 的资料里没写左右做什么）。左右手一样。
 *
 * 回调在 Spatial SDK 的帧循环里调，不一定是主线程；PlayerActivity 自己切回主线程再碰 ExoPlayer。
 */
class ControllerInput(
    private val onAction: (PadAction) -> Unit,
    /**
     * 扳机按下，带上那只手柄的射线这一刻指着的实体（没指着东西是 null）。PlayerActivity 据此判断是「点面板」
     * 还是「收起面板」。以前靠「按下后 180 毫秒内面板有没有收到按下事件」猜，要等、也不保险；
     * 照 PremiumMediaSample 的 PointerInfoSystem 直接做射线检测。
     */
    private val onTrigger: (Entity?) -> Unit,
    /**
     * 片库面板开着：摇杆归面板滚动（ISDK 把它翻译成触摸滚动），握持归面板抓着挪（Grabbable），
     * 我们这边不再快进、缩放、拖画面，免得两边一起动（docs/client/quest_vr_app.md 第 2.1 节）。按键照常报。
     */
    private val libraryOpen: () -> Boolean,
    private val onDrag: PadDrag,
    private val onZoom: PadZoom,
) : SystemBase() {
  private var lastFrameMs = 0L
  private var zooming = false

  /** 按住连发：每个操作下一次触发的时间。 */
  private val nextRepeat = mutableMapOf<PadAction, Long>()

  /**
   * 摇杆锁轴：推出去时先到哪个方向就只认那个方向，回中前不换。摇杆往上推时手指稍微偏一点，
   * 左右的位也会亮，不锁的话往上推会顺带快进（2026-10-29 用户实测）。0 = 回中，1 = 左右，2 = 上下。
   */
  private var stickAxis = 0

  /** 这次握持里推过摇杆（换段）：到松开握持前都不拖画面。 */
  private var stickDuringGrip = false

  /**
   * 摇杆回弹：松手时摇杆弹回中间会冲过头，往上推松手的那一下会短暂亮「下」（左右也一样）。
   * 不挡的话「放大」后马上又「缩小」，看起来是闪一下又还原（2026-10-29 用户实测）。
   * 某个方向刚松开 0.25 秒内新亮起的方向一律不算，直到它也松开。
   */
  private var prevThumb = 0
  private var lastThumbRelease = 0L
  private var suppressed = 0

  /** 正按着握持键的那只手柄，和上一帧它指的方向。 */
  private var grabbing: Entity? = null
  private var lastYaw = 0f
  private var lastPitch = 0f

  override fun execute() {
    val b = ButtonBits
    var state = 0
    var changed = 0
    var squeezing: Entity? = null
    // 左右手各一个 Controller，按键位不重叠，合在一起看
    for (entity in Query.where { has(Controller.id) }.eval()) {
      val c = entity.getComponent<Controller>()
      if (!c.isActive) continue
      if (c.buttonState and c.changedButtons and (b.ButtonTriggerR or b.ButtonTriggerL) != 0) {
        onTrigger(pointedAt(entity))
      }
      state = state or c.buttonState
      changed = changed or c.changedButtons
      if (c.buttonState and (b.ButtonSqueezeL or b.ButtonSqueezeR) != 0 &&
          (squeezing == null || entity == grabbing)) {
        squeezing = entity
      }
    }
    fun pressed(bits: Int) = state and changed and bits != 0

    // A 暂停继续；X（左手）开关片库（JellyQuest 也是 X 开关片库）。以前 A、X 都是暂停
    if (pressed(b.ButtonA)) onAction(PadAction.PlayPause)
    if (pressed(b.ButtonX)) onAction(PadAction.Library)
    if (pressed(b.ButtonB or b.ButtonY)) onAction(PadAction.Back)

    val now = SystemClock.uptimeMillis()
    if (libraryOpen()) {
      nextRepeat.clear()
      if (zooming) {
        zooming = false
        onZoom.zoomEnd()
      }
      drag(null)
      prevThumb = 0
      stickAxis = 0
      return
    }
    val horizontal = b.ButtonThumbRL or b.ButtonThumbLL or b.ButtonThumbRR or b.ButtonThumbLR
    val vertical = b.ButtonThumbRU or b.ButtonThumbLU or b.ButtonThumbRD or b.ButtonThumbLD
    val thumb = state and (horizontal or vertical)
    if (prevThumb and thumb.inv() != 0) lastThumbRelease = now
    val newly = thumb and prevThumb.inv()
    if (newly != 0 && now - lastThumbRelease < REBOUND_MS) suppressed = suppressed or newly
    suppressed = suppressed and thumb
    prevThumb = thumb
    state = state and suppressed.inv()
    stickAxis =
        when {
          state and (horizontal or vertical) == 0 -> 0
          stickAxis != 0 -> stickAxis
          state and vertical != 0 -> 2
          else -> 1
        }
    // 没锁到的那个方向当作没推（state 里清掉），按住连发的计时也跟着重置
    val h = if (stickAxis == 1) state else state and horizontal.inv()
    val v = if (stickAxis == 2) state else state and vertical.inv()
    if (squeezing != null) {
      // 握持 + 摇杆左右 = 上一段 / 下一段（照 Skybox，用户 2026-10-30 要的）。只认刚推下去的那一下，不连发；
      // 这次握持里推过摇杆就不再拖画面，免得换段时手一抖画面也跟着转
      if (h and changed and (b.ButtonThumbRL or b.ButtonThumbLL) != 0) onAction(PadAction.PrevSegment)
      if (h and changed and (b.ButtonThumbRR or b.ButtonThumbLR) != 0) onAction(PadAction.NextSegment)
      if (state and (horizontal or vertical) != 0) stickDuringGrip = true
      nextRepeat.clear()
    } else {
      stickDuringGrip = false
      repeatable(PadAction.SeekBack, b.ButtonThumbRL or b.ButtonThumbLL, h, changed, now)
      repeatable(PadAction.SeekForward, b.ButtonThumbRR or b.ButtonThumbLR, h, changed, now)
    }
    // 帧间隔封顶 0.1 秒：卡了一下也不会一下缩放一大截
    val dt = (now - lastFrameMs).coerceIn(0L, 100L) / 1000f
    lastFrameMs = now
    val up = v and (b.ButtonThumbRU or b.ButtonThumbLU) != 0
    val down = v and (b.ButtonThumbRD or b.ButtonThumbLD) != 0
    if (up != down && squeezing == null) {
      zooming = true
      onZoom.zoom(if (up) dt else -dt)
    } else if (zooming) {
      zooming = false
      onZoom.zoomEnd()
    }

    drag(if (stickDuringGrip) null else squeezing)
  }

  /** 这只手柄的射线指着哪个实体（画面、字幕层不接射线，指着它们算没指着东西）。 */
  private fun pointedAt(controller: Entity): Entity? =
      try {
        val pose = controller.getComponent<Transform>().transform
        getScene().lineSegmentIntersect(pose.t, pose * Vector3(0f, 0f, RAY_LENGTH))?.entity
      } catch (e: Exception) {
        null
      }

  /** 握持键按住时，手柄指向转了多少，画面就跟着转多少（4XVR 的「拖拽屏幕」）。 */
  private fun drag(squeezing: Entity?) {
    if (squeezing == null) {
      if (grabbing != null) {
        grabbing = null
        onDrag.dragEnd()
      }
      return
    }
    val dir = squeezing.getComponent<Transform>().transform.forward()
    val yaw = Math.toDegrees(atan2(dir.x, dir.z).toDouble()).toFloat()
    val pitch = Math.toDegrees(asin(dir.y.coerceIn(-1f, 1f).toDouble())).toFloat()
    if (grabbing != squeezing) {
      grabbing = squeezing
      onDrag.dragStart()
    } else {
      var dy = yaw - lastYaw
      // 跨过 ±180° 时取短的那边
      if (dy > 180f) dy -= 360f
      if (dy < -180f) dy += 360f
      val dp = pitch - lastPitch
      if (dy != 0f || dp != 0f) onDrag.drag(dy, dp)
    }
    lastYaw = yaw
    lastPitch = pitch
  }

  /** 刚推下去触发一次；按住半秒后每 0.15 秒再触发一次（快进一分钟、调音量不用推很多下）。 */
  private fun repeatable(action: PadAction, bits: Int, state: Int, changed: Int, now: Long) {
    if (state and bits == 0) {
      nextRepeat.remove(action)
      return
    }
    if (changed and bits != 0 || action !in nextRepeat) {
      onAction(action)
      nextRepeat[action] = now + 500
    } else if (now >= nextRepeat.getValue(action)) {
      onAction(action)
      nextRepeat[action] = now + 150
    }
  }

  companion object {
    private const val REBOUND_MS = 250L

    /** 射线检测多远（米）：面板最远放几米，够用就行。 */
    private const val RAY_LENGTH = 10f

    /** 方向向量的水平角（度），和 drag 里同一个约定，PlayerActivity 转画面时用。 */
    fun yawOf(v: Vector3): Float = Math.toDegrees(atan2(v.x, v.z).toDouble()).toFloat()
  }
}
