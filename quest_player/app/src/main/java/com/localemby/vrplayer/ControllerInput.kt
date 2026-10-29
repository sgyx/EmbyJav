package com.localemby.vrplayer

import android.os.SystemClock
import com.meta.spatial.core.Query
import com.meta.spatial.core.SystemBase
import com.meta.spatial.runtime.ButtonBits
import com.meta.spatial.toolkit.Controller

/** 手柄能触发的操作。 */
enum class PadAction { PlayPause, ToggleControls, Wake, SeekBack, SeekForward, VolumeUp, VolumeDown }

/**
 * 每帧读一次手柄按键，翻译成播放操作。键位照 4XVR / Skybox 的习惯，左右手一样：
 * A / X 暂停继续，B / Y 显示隐藏控制面板，扳机在面板隐藏时叫出面板（面板显示时扳机是点按钮，不抢），
 * 摇杆左右快退快进、上下音量，按住不放连续触发。
 *
 * [onAction] 在 Spatial SDK 的帧循环里调，不一定是主线程；PlayerActivity 自己切回主线程再碰 ExoPlayer。
 */
class ControllerInput(private val onAction: (PadAction) -> Unit) : SystemBase() {
  /** 按住连发：每个操作下一次触发的时间。 */
  private val nextRepeat = mutableMapOf<PadAction, Long>()

  override fun execute() {
    var state = 0
    var changed = 0
    // 左右手各一个 Controller，按键位不重叠，合在一起看
    for (entity in Query.where { has(Controller.id) }.eval()) {
      val c = entity.getComponent<Controller>()
      if (!c.isActive) continue
      state = state or c.buttonState
      changed = changed or c.changedButtons
    }
    val b = ButtonBits
    fun pressed(bits: Int) = state and changed and bits != 0

    if (pressed(b.ButtonA or b.ButtonX)) onAction(PadAction.PlayPause)
    if (pressed(b.ButtonB or b.ButtonY)) onAction(PadAction.ToggleControls)
    if (pressed(b.ButtonTriggerR or b.ButtonTriggerL)) onAction(PadAction.Wake)

    val now = SystemClock.uptimeMillis()
    repeatable(PadAction.SeekBack, b.ButtonThumbRL or b.ButtonThumbLL, state, changed, now)
    repeatable(PadAction.SeekForward, b.ButtonThumbRR or b.ButtonThumbLR, state, changed, now)
    repeatable(PadAction.VolumeUp, b.ButtonThumbRU or b.ButtonThumbLU, state, changed, now)
    repeatable(PadAction.VolumeDown, b.ButtonThumbRD or b.ButtonThumbLD, state, changed, now)
  }

  /** 刚推下去触发一次；按住半秒后每 0.25 秒再触发一次（快进一分钟不用推六下）。 */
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
      nextRepeat[action] = now + 250
    }
  }
}
