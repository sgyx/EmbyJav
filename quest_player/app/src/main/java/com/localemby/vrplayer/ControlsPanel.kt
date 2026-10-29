package com.localemby.vrplayer

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Button
import androidx.compose.material.ButtonDefaults
import androidx.compose.material.Slider
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 面板要显示的东西。PlayerActivity 在主线程里改，Compose 自动刷新。 */
class PlayerUiState {
  val title: MutableState<String> = mutableStateOf("")
  val segment: MutableState<String> = mutableStateOf("")
  val projection: MutableState<String> = mutableStateOf("")
  val positionMs: MutableState<Long> = mutableStateOf(0L)
  val durationMs: MutableState<Long> = mutableStateOf(0L)
  val playing: MutableState<Boolean> = mutableStateOf(false)
  val buffering: MutableState<Boolean> = mutableStateOf(false)
  val hasNext: MutableState<Boolean> = mutableStateOf(false)
  val message: MutableState<String> = mutableStateOf("")
  val speed: MutableState<String> = mutableStateOf("1.0x")
  val subtitle: MutableState<String> = mutableStateOf("字幕：关")
  val flat: MutableState<Boolean> = mutableStateOf(false)

  /** 当前这句字幕（多行用换行连起来）；空就是没有。 */
  val cue: MutableState<String> = mutableStateOf("")

  /** 面板藏起来时的短提示（音量、快进到哪），画在字幕层上方。 */
  val hint: MutableState<String> = mutableStateOf("")
}

interface PlayerControls {
  fun togglePlay()

  fun seekBy(ms: Long)

  fun seekTo(ms: Long)

  fun nextSegment()

  fun cycleSpeed()

  fun cycleSubtitle()

  fun cycleProjection()

  fun recenter()

  /** 画面整体上下转（躺着看）：正数往上。 */
  fun tilt(degrees: Float)

  /** 平面屏幕拉近（负数）/ 推远（正数），单位米。 */
  fun moveScreen(meters: Float)

  /** 平面屏幕放大（大于 1）/ 缩小。 */
  fun scaleScreen(factor: Float)

  fun exit()

  /** 面板上有任何指针动作（悬停、点按）：推迟自动隐藏。 */
  fun onActivity()
}

private val Gold = Color(0xFFD8B87A)
private val Muted = Color(0xFFB8B0A4)

/** 控制面板：大按钮，手柄射线好点。样子以后再按 EmbyJav 的「暗房画廊」风格做。 */
@Composable
fun ControlsPanel(ui: PlayerUiState, c: PlayerControls) {
  // 拖动进度条时先只动滑块，松手再跳，免得边拖边发几十次跳转
  val dragging = remember { mutableStateOf<Float?>(null) }
  val duration = ui.durationMs.value.coerceAtLeast(1L)
  Column(
      modifier =
          Modifier.fillMaxSize()
              // 只看不拦：射线在面板上动一下就算在用，面板不自动隐藏
              .pointerInput(Unit) {
                awaitPointerEventScope {
                  while (true) {
                    awaitPointerEvent(PointerEventPass.Initial)
                    c.onActivity()
                  }
                }
              }
              .background(Color(0xE6151311), RoundedCornerShape(24.dp))
              .padding(horizontal = 28.dp, vertical = 16.dp),
      verticalArrangement = Arrangement.SpaceBetween,
  ) {
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text(ui.title.value, color = Color.White, fontSize = 26.sp)
      Spacer(Modifier.width(16.dp))
      Text(
          listOf(ui.segment.value, ui.projection.value, if (ui.buffering.value) "缓冲中…" else "")
              .filter { it.isNotEmpty() }
              .joinToString("  ·  "),
          color = Muted,
          fontSize = 18.sp,
      )
    }
    if (ui.message.value.isNotEmpty()) {
      Text(ui.message.value, color = Gold, fontSize = 18.sp)
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text(clock(dragging.value?.toLong() ?: ui.positionMs.value), color = Color.White, fontSize = 18.sp)
      Slider(
          value = dragging.value ?: ui.positionMs.value.toFloat(),
          onValueChange = { dragging.value = it },
          onValueChangeFinished = {
            dragging.value?.let { c.seekTo(it.toLong()) }
            dragging.value = null
          },
          valueRange = 0f..duration.toFloat(),
          modifier = Modifier.weight(1f).padding(horizontal = 12.dp),
      )
      Text(clock(ui.durationMs.value), color = Color.White, fontSize = 18.sp)
    }
    // 第一排：看片时最常用的
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
      Btn("-10 秒") { c.seekBy(-10_000) }
      Btn(if (ui.playing.value) "暂停" else "播放", primary = true) { c.togglePlay() }
      Btn("+10 秒") { c.seekBy(10_000) }
      if (ui.hasNext.value) Btn("下一段") { c.nextSegment() }
      Btn(ui.speed.value) { c.cycleSpeed() }
      Btn(ui.subtitle.value) { c.cycleSubtitle() }
      Spacer(Modifier.weight(1f))
      Btn("退出") { c.exit() }
    }
    // 第二排：调画面。平面片多出距离和大小
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
      Btn("换投影") { c.cycleProjection() }
      Btn("摆正") { c.recenter() }
      Btn("上移") { c.tilt(5f) }
      Btn("下移") { c.tilt(-5f) }
      if (ui.flat.value) {
        Btn("拉近") { c.moveScreen(-0.25f) }
        Btn("推远") { c.moveScreen(0.25f) }
        Btn("放大") { c.scaleScreen(1.1f) }
        Btn("缩小") { c.scaleScreen(1 / 1.1f) }
      }
    }
    Text(
        "A / X 暂停  ·  B / Y 隐藏面板  ·  摇杆 ←→ 快退快进、↑↓ 音量  ·  面板隐藏时按扳机叫出",
        color = Muted,
        fontSize = 14.sp,
    )
  }
}

/**
 * 字幕层：透明面板，字幕贴底，面板隐藏时的提示在上面。
 * 字幕用白字加黑影，压在任何画面上都看得清；不画底框，免得挡太多画面。
 */
@Composable
fun SubtitleOverlay(ui: PlayerUiState) {
  Box(modifier = Modifier.fillMaxSize()) {
    if (ui.hint.value.isNotEmpty()) {
      Text(
          ui.hint.value,
          color = Color.White,
          fontSize = 22.sp,
          modifier =
              Modifier.align(Alignment.TopCenter)
                  .background(Color(0xCC161616), RoundedCornerShape(999.dp))
                  .padding(horizontal = 18.dp, vertical = 8.dp),
      )
    }
    if (ui.cue.value.isNotEmpty()) {
      Text(
          ui.cue.value,
          textAlign = TextAlign.Center,
          style =
              TextStyle(
                  color = Color.White,
                  fontSize = 34.sp,
                  lineHeight = 42.sp,
                  shadow = Shadow(Color.Black, blurRadius = 8f),
              ),
          modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(bottom = 8.dp),
      )
    }
  }
}

@Composable
private fun Btn(label: String, primary: Boolean = false, onClick: () -> Unit) {
  Button(
      onClick = onClick,
      colors =
          ButtonDefaults.buttonColors(
              backgroundColor = if (primary) Gold else Color(0xFF2A2622),
              contentColor = if (primary) Color(0xFF151311) else Color.White,
          ),
      shape = RoundedCornerShape(14.dp),
  ) {
    Text(label, fontSize = 18.sp)
  }
}

fun clock(ms: Long): String {
  val s = (ms / 1000).coerceAtLeast(0)
  return "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60)
}
