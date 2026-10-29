package com.localemby.vrplayer

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 控制面板要显示的东西。PlayerActivity 在主线程里改，Compose 自动刷新。 */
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
}

interface PlayerControls {
  fun togglePlay()

  fun seekBy(ms: Long)

  fun seekTo(ms: Long)

  fun nextSegment()

  fun cycleProjection()

  fun recenter()

  fun exit()
}

private val Gold = Color(0xFFD8B87A)

/** 试验版的控制面板：大按钮，手柄射线好点。样子以后再按 EmbyJav 的「暗房画廊」风格做。 */
@Composable
fun ControlsPanel(ui: PlayerUiState, c: PlayerControls) {
  // 拖动进度条时先只动滑块，松手再跳，免得边拖边发几十次跳转
  val dragging = remember { mutableStateOf<Float?>(null) }
  val duration = ui.durationMs.value.coerceAtLeast(1L)
  Column(
      modifier =
          Modifier.fillMaxSize()
              .background(Color(0xE6151311), RoundedCornerShape(24.dp))
              .padding(horizontal = 28.dp, vertical = 18.dp),
      verticalArrangement = Arrangement.SpaceBetween,
  ) {
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text(ui.title.value, color = Color.White, fontSize = 26.sp)
      Spacer(Modifier.width(16.dp))
      Text(
          listOf(ui.segment.value, ui.projection.value, if (ui.buffering.value) "缓冲中…" else "")
              .filter { it.isNotEmpty() }
              .joinToString("  ·  "),
          color = Color(0xFFB8B0A4),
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
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      Btn("-10 秒") { c.seekBy(-10_000) }
      Btn(if (ui.playing.value) "暂停" else "播放", primary = true) { c.togglePlay() }
      Btn("+10 秒") { c.seekBy(10_000) }
      if (ui.hasNext.value) Btn("下一段") { c.nextSegment() }
      Btn("换投影") { c.cycleProjection() }
      Btn("摆正") { c.recenter() }
      Btn("退出") { c.exit() }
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

private fun clock(ms: Long): String {
  val s = (ms / 1000).coerceAtLeast(0)
  return "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60)
}
