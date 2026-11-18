package com.localemby.vrplayer

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Slider
import androidx.compose.material.SliderDefaults
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 弹出卡片（Skybox 是点哪个图标，就在那个图标上方弹一张卡片）。 */
enum class SubPanel { None, Volume, Subtitle, Settings, Format, Segments }

/** 面板要显示的东西。PlayerActivity 在主线程里改，Compose 自动刷新。 */
class PlayerUiState {
  val title: MutableState<String> = mutableStateOf("")
  val segment: MutableState<String> = mutableStateOf("")
  val positionMs: MutableState<Long> = mutableStateOf(0L)
  val durationMs: MutableState<Long> = mutableStateOf(0L)
  val playing: MutableState<Boolean> = mutableStateOf(false)
  val message: MutableState<String> = mutableStateOf("")
  val clock: MutableState<String> = mutableStateOf("")
  val battery: MutableState<Int> = mutableStateOf(-1)

  val sub: MutableState<SubPanel> = mutableStateOf(SubPanel.None)
  val segments: MutableState<List<String>> = mutableStateOf(emptyList())
  val segmentIndex: MutableState<Int> = mutableStateOf(0)
  val projection: MutableState<Projection> = mutableStateOf(Projection.Dome180Sbs)
  val speed: MutableState<Float> = mutableStateOf(1f)

  /** 字幕 / 音轨的名字和当前选中的（字幕 -1 = 关）。 */
  val subtitleTracks: MutableState<List<String>> = mutableStateOf(emptyList())
  val subtitleSelected: MutableState<Int> = mutableStateOf(-1)
  val subtitleSize: MutableState<Float> = mutableStateOf(PlayerPrefs.DEFAULT_SUBTITLE_SIZE)
  val audioTracks: MutableState<List<String>> = mutableStateOf(emptyList())
  val audioSelected: MutableState<Int> = mutableStateOf(0)

  /** 字幕卡片上的分页：字幕 / 音轨（Skybox 是同一张卡片两个页签）。 */
  val subtitleTab: MutableState<Int> = mutableStateOf(0)

  /** 系统媒体音量 0–1。 */
  val volume: MutableState<Float> = mutableStateOf(0.5f)
  val screenDistance: MutableState<Float> = mutableStateOf(PlayerPrefs.DEFAULT_DISTANCE)
  val screenWidth: MutableState<Float> = mutableStateOf(PlayerPrefs.DEFAULT_WIDTH)
  val vrZoom: MutableState<Float> = mutableStateOf(0f)
  val tilt: MutableState<Float> = mutableStateOf(0f)
  val screenHeight: MutableState<Float> = mutableStateOf(0f)

  /** 单眼看（3D 片两只眼看同一半画面）、亮度、对比度、锐化。 */
  val mono: MutableState<Boolean> = mutableStateOf(false)
  val brightness: MutableState<Float> = mutableStateOf(0f)
  val contrast: MutableState<Float> = mutableStateOf(1f)
  val sharpen: MutableState<Boolean> = mutableStateOf(false)

  /** 照现在的速度播完整部（含后面的分段）是几点，例如「23:41」；不知道时长时是空的（JellyTheatre 控制条上有）。 */
  val finishAt: MutableState<String> = mutableStateOf("")

  /** 当前这句字幕（多行用换行连起来）；空就是没有。 */
  val cue: MutableState<String> = mutableStateOf("")

  /** 面板藏起来时的短提示（音量、快进到哪），画在字幕层上方。 */
  val hint: MutableState<String> = mutableStateOf("")
}

interface PlayerControls {
  fun togglePlay()

  fun seekTo(ms: Long)

  fun playSegment(index: Int)

  fun setSpeed(speed: Float)

  /** -1 = 关。 */
  fun selectSubtitle(index: Int)

  fun setSubtitleSize(sp: Float)

  fun selectAudio(index: Int)

  fun setProjection(p: Projection)

  fun setVolume(fraction: Float)

  fun setScreenDistance(meters: Float)

  fun setScreenWidth(meters: Float)

  /** VR 片放大缩小，见 [PlayerPrefs.vrZoom]。 */
  fun setVrZoom(zoom: Float)

  /** 画面整体上下转（倾角）：正数往上。 */
  fun setTilt(degrees: Float)

  /** 平面屏幕上下平移（米）。 */
  fun setScreenHeight(meters: Float)

  fun setMono(on: Boolean)

  fun setBrightness(v: Float)

  fun setContrast(v: Float)

  fun setSharpen(on: Boolean)

  /**
   * 重置视角：画面摆回现在看的正前方、倾角归零，大小不动。握持键拖歪了、长按 Meta 键又不管用时用
   * （网上 HereSphere 用户也反映拖动 / 缩放后要「reset view」，有的应用长按 Meta 不生效，另放了按钮）。
   */
  fun resetView()

  /** 屏幕距离、大小、倾角回到默认，并摆到正前方。 */
  fun resetScreen()

  /** 打开 / 收起弹出卡片（要重新摆卡片的位置，所以交给 PlayerActivity）。 */
  fun openSub(p: SubPanel)

  fun exit()

  /** 叫出片库（圆钮；手柄上是 X 键）。 */
  fun openLibrary()

  /** 射线在面板上按下：算一次操作，推迟自动隐藏。点没点在面板上由 PlayerActivity.onTrigger 用射线检测判断。 */
  fun onPress()
}

// 排布照 Skybox，颜色照 EmbyJav 的「暗房画廊」（docs/client/structure.md）：暖调墨黑底、香槟金强调，
// 片库面板也用这一套，整个应用一个调性（用户 2026-10-30 定，以前是 Skybox 的黄色）。片库面板（LibraryPanel）共用这些颜色
internal val Accent = Color(0xFFD9B98A)
internal val Ink = Color(0xFFF2EEE7)
internal val Muted = Color(0xFFA7A199)
internal val Dim = Color(0xFF6C6862)
internal val BarBg = Color(0xF01B1A19)
internal val CardBg = Color(0xF21F1E1C)
internal val CellBg = Color(0xFF2E2C29)
internal val Line = Color(0x1FFFFFFF)

/** 金色底上的字：深色。 */
internal val OnAccent = Color(0xFF1A1714)

// 各块面板的 dp 大小。PlayerActivity 按同一个每米 dp 数换成米、摆位置，改了这里那边自动跟着变。
const val BAR_WIDTH_DP = 720
const val BAR_HEIGHT_DP = 200 // 控制条 150 + 下面的时间电量小条
const val BUTTONS_WIDTH_DP = 300
const val BUTTONS_HEIGHT_DP = 72
const val CARD_WIDTH_DP = 340
const val CARD_HEIGHT_DP = 520

/** 每块面板的根：射线按下时告诉 PlayerActivity（推迟自动隐藏）。只看不拦。 */
private fun Modifier.reportPress(c: PlayerControls): Modifier =
    pointerInput(Unit) {
      awaitPointerEventScope {
        while (true) {
          val e = awaitPointerEvent(PointerEventPass.Initial)
          if (e.type == PointerEventType.Press) c.onPress()
        }
      }
    }

/**
 * 控制条，照 Skybox（2026-10-29 Quest 上截图对着做的）：上面居中片名；中间一行左边音量、字幕，
 * 中间上一段、暂停（大）、下一段，右边设置、格式；下面左当前时间、黄色进度条、右总时长；
 * 控制条下方居中一个小条显示电量和时间。
 */
@Composable
fun ControlBar(ui: PlayerUiState, c: PlayerControls) {
  // 拖动进度条时先只动滑块，松手再跳，免得边拖边发几十次跳转
  val dragging = remember { mutableStateOf<Float?>(null) }
  val duration = ui.durationMs.value.coerceAtLeast(1L)
  Column(Modifier.fillMaxSize().reportPress(c), horizontalAlignment = Alignment.CenterHorizontally) {
    Column(
        Modifier.fillMaxWidth()
            .height(150.dp)
            .background(BarBg, RoundedCornerShape(22.dp))
            .border(1.dp, Line, RoundedCornerShape(22.dp))
            .padding(horizontal = 22.dp, vertical = 10.dp),
    ) {
      val info =
          listOf(ui.segment.value, ui.message.value)
              .filter { it.isNotEmpty() }
      Text(
          (listOf(ui.title.value) + info).joinToString("  ·  "),
          color = if (ui.message.value.isNotEmpty()) Accent else Muted,
          fontSize = 14.sp,
          fontWeight = FontWeight.SemiBold,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
          textAlign = TextAlign.Center,
          modifier = Modifier.fillMaxWidth(),
      )
      Box(Modifier.fillMaxWidth().height(60.dp)) {
        Row(Modifier.align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
          IconTap(Glyph.Volume, active = ui.sub.value == SubPanel.Volume) { c.openSub(SubPanel.Volume) }
          Spacer(Modifier.width(14.dp))
          IconTap(Glyph.Subtitle, active = ui.sub.value == SubPanel.Subtitle) { c.openSub(SubPanel.Subtitle) }
        }
        Row(Modifier.align(Alignment.Center), verticalAlignment = Alignment.CenterVertically) {
          val i = ui.segmentIndex.value
          IconTap(Glyph.Previous, enabled = i > 0) { c.playSegment(i - 1) }
          Spacer(Modifier.width(26.dp))
          IconTap(if (ui.playing.value) Glyph.Pause else Glyph.Play, size = 44.dp) { c.togglePlay() }
          Spacer(Modifier.width(26.dp))
          IconTap(Glyph.Next, enabled = i < ui.segments.value.lastIndex) { c.playSegment(i + 1) }
        }
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically) {
          IconTap(Glyph.Settings, active = ui.sub.value == SubPanel.Settings) { c.openSub(SubPanel.Settings) }
          Spacer(Modifier.width(14.dp))
          IconTap(Glyph.Format, active = ui.sub.value == SubPanel.Format) { c.openSub(SubPanel.Format) }
        }
      }
      Row(verticalAlignment = Alignment.CenterVertically) {
        Text(clock(dragging.value?.toLong() ?: ui.positionMs.value), color = Muted, fontSize = 13.sp)
        Slider(
            value = dragging.value ?: ui.positionMs.value.toFloat(),
            onValueChange = { dragging.value = it },
            onValueChangeFinished = {
              dragging.value?.let { c.seekTo(it.toLong()) }
              dragging.value = null
            },
            valueRange = 0f..duration.toFloat(),
            colors =
                SliderDefaults.colors(
                    thumbColor = Color.White,
                    activeTrackColor = Accent,
                    inactiveTrackColor = Color(0x40FFFFFF),
                ),
            modifier = Modifier.weight(1f).padding(horizontal = 10.dp),
        )
        Text(clock(ui.durationMs.value), color = Muted, fontSize = 13.sp)
      }
    }
    Spacer(Modifier.height(10.dp))
    // 电量和时间的小条
    Row(
        Modifier.background(BarBg, RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
      if (ui.battery.value >= 0) {
        Text("${ui.battery.value}%", color = Ink, fontSize = 12.sp)
        Spacer(Modifier.width(10.dp))
      }
      Text(ui.clock.value, color = Ink, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
      if (ui.finishAt.value.isNotEmpty()) {
        Spacer(Modifier.width(10.dp))
        Text("${ui.finishAt.value} 看完", color = Muted, fontSize = 12.sp)
      }
    }
  }
}

/** 控制条上方的一排圆钮（Skybox：关闭、播放列表、场景）。我们是关闭、片库、分段（多段片才有）。 */
@Composable
fun RoundButtons(ui: PlayerUiState, c: PlayerControls) {
  Row(
      Modifier.fillMaxSize().reportPress(c),
      horizontalArrangement = Arrangement.spacedBy(28.dp, Alignment.CenterHorizontally),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    RoundIcon(Glyph.Close) { c.exit() }
    RoundIcon(Glyph.Library) { c.openLibrary() }
    if (ui.segments.value.size > 1) {
      RoundIcon(Glyph.List, active = ui.sub.value == SubPanel.Segments) { c.openSub(SubPanel.Segments) }
    }
  }
}

/** 弹出卡片：内容贴卡片面板的底边，PlayerActivity 把卡片面板摆在对应图标正上方。 */
@Composable
fun PopupCard(ui: PlayerUiState, c: PlayerControls) {
  val sub = ui.sub.value
  Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
    if (sub == SubPanel.None) return@Box
    Column(
        Modifier.then(if (sub == SubPanel.Volume) Modifier.width(96.dp) else Modifier.fillMaxWidth())
            .reportPress(c)
            // 内容比卡片高时（设置、格式卡片项目多）能拖着滚，不会被截掉
            .verticalScroll(rememberScrollState())
            .background(CardBg, RoundedCornerShape(20.dp))
            .border(1.dp, Line, RoundedCornerShape(20.dp))
            .padding(16.dp),
    ) {
      when (sub) {
        SubPanel.Volume -> VolumeCard(ui, c)
        SubPanel.Subtitle -> SubtitleCard(ui, c)
        SubPanel.Settings -> SettingsCard(ui, c)
        SubPanel.Format -> FormatCard(ui, c)
        SubPanel.Segments -> {
          Title("分段")
          ui.segments.value.forEachIndexed { i, name ->
            ListRow(name, i == ui.segmentIndex.value) { c.playSegment(i) }
          }
        }
        SubPanel.None -> {}
      }
    }
  }
}

/** 竖着的音量条：点或拖都行。 */
@Composable
private fun VolumeCard(ui: PlayerUiState, c: PlayerControls) {
  Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
    Text("${(ui.volume.value * 100).toInt()}", color = Ink, fontSize = 15.sp)
    Spacer(Modifier.height(10.dp))
    Box(
        Modifier.width(36.dp)
            .height(200.dp)
            .pointerInput(Unit) { detectTapGestures { p -> c.setVolume(1f - p.y / size.height) } }
            .pointerInput(Unit) {
              detectDragGestures { change, _ -> c.setVolume(1f - change.position.y / size.height) }
            },
        contentAlignment = Alignment.BottomCenter,
    ) {
      Box(Modifier.width(6.dp).fillMaxHeight().background(Color(0x40FFFFFF), RoundedCornerShape(3.dp)))
      Box(
          Modifier.width(6.dp)
              .fillMaxHeight(ui.volume.value.coerceIn(0f, 1f))
              .background(Accent, RoundedCornerShape(3.dp)))
    }
  }
}

/** 字幕卡片：上面两个页签「字幕 / 音轨」，下面是列表；字幕页底下是字号。 */
@Composable
private fun SubtitleCard(ui: PlayerUiState, c: PlayerControls) {
  Row(Modifier.fillMaxWidth()) {
    Tab("字幕", ui.subtitleTab.value == 0, Modifier.weight(1f)) { ui.subtitleTab.value = 0 }
    Tab("音轨", ui.subtitleTab.value == 1, Modifier.weight(1f)) { ui.subtitleTab.value = 1 }
  }
  Divider()
  if (ui.subtitleTab.value == 0) {
    if (ui.subtitleTracks.value.isEmpty()) {
      Note("无字幕")
      Note("Emby 里这一段没有外挂字幕，视频里也没有内嵌字幕。")
    } else {
      ListRow("关闭", ui.subtitleSelected.value < 0) { c.selectSubtitle(-1) }
      ui.subtitleTracks.value.forEachIndexed { i, name ->
        ListRow(name, i == ui.subtitleSelected.value) { c.selectSubtitle(i) }
      }
    }
    Spacer(Modifier.height(8.dp))
    Divider()
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text("字号", color = Muted, fontSize = 14.sp)
      Spacer(Modifier.weight(1f))
      listOf(26f to "小", 34f to "中", 44f to "大").forEach { (size, label) ->
        Segment(label, ui.subtitleSize.value == size) { c.setSubtitleSize(size) }
      }
    }
  } else {
    if (ui.audioTracks.value.isEmpty()) Note("只有一条音轨")
    else ui.audioTracks.value.forEachIndexed { i, name -> ListRow(name, i == ui.audioSelected.value) { c.selectAudio(i) } }
  }
}

/** 设置卡片（Skybox 齿轮）：画面一组滑块（倾角、平面片的大小和距离），播放速度。 */
@Composable
private fun SettingsCard(ui: PlayerUiState, c: PlayerControls) {
  Row(verticalAlignment = Alignment.CenterVertically) {
    Title("画面")
    Spacer(Modifier.weight(1f))
    Text(
        "重置",
        color = Muted,
        fontSize = 14.sp,
        modifier = Modifier.clickable { c.resetScreen() }.padding(6.dp),
    )
  }
  Box(
      Modifier.fillMaxWidth()
          .padding(vertical = 4.dp)
          .clickable { c.resetView() }
          .background(CellBg, RoundedCornerShape(10.dp))
          .padding(vertical = 10.dp),
      contentAlignment = Alignment.Center,
  ) {
    Text("重置视角", color = Ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
  }
  Stepper("倾角", "%.0f".format(ui.tilt.value), ui.tilt.value, TILT_MIN..TILT_MAX, 5f) { c.setTilt(it) }
  if (ui.projection.value != Projection.Flat) {
    Stepper("大小", "%+.0f".format(ui.vrZoom.value * 100), ui.vrZoom.value, VR_ZOOM_MIN..VR_ZOOM_MAX, 0.05f) {
      c.setVrZoom(it)
    }
  } else {
    Stepper("大小", "%.1f".format(ui.screenWidth.value), ui.screenWidth.value, 1f..12f, 0.2f) { c.setScreenWidth(it) }
    Stepper("距离", "%.1f".format(ui.screenDistance.value), ui.screenDistance.value, 1f..8f, 0.2f) {
      c.setScreenDistance(it)
    }
    Stepper("高度", "%+.1f".format(ui.screenHeight.value), ui.screenHeight.value, -2f..2f, 0.1f) {
      c.setScreenHeight(it)
    }
  }
  Divider()
  Title("播放速度")
  Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
    SPEEDS.forEach { s -> Segment(if (s == 1f) "1" else s.toString(), ui.speed.value == s) { c.setSpeed(s) } }
  }
}

/** 格式卡片（Skybox 立方体图标）：2D / 3D 左右 / 3D 上下 × 平面 / VR 180 / VR 360，换了这部片会记住。 */
@Composable
private fun FormatCard(ui: PlayerUiState, c: PlayerControls) {
  Title("格式")
  val p = ui.projection.value
  val shape = if (p == Projection.Flat) 0 else if (p.is360) 2 else 1
  val stereo = if (p == Projection.Flat) 0 else if (p.topBottom) 2 else 1
  Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    FormatCell("平面", shape == 0, Modifier.weight(1f)) { c.setProjection(Projection.Flat) }
    FormatCell("VR 180°", shape == 1, Modifier.weight(1f)) { c.setProjection(Projection.of(180, stereo == 2)) }
    FormatCell("VR 360°", shape == 2, Modifier.weight(1f)) { c.setProjection(Projection.of(360, stereo == 2)) }
  }
  Spacer(Modifier.height(10.dp))
  if (p != Projection.Flat) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
      val deg = if (p.is360) 360 else 180
      FormatCell("3D 左右", stereo == 1, Modifier.weight(1f)) { c.setProjection(Projection.of(deg, false)) }
      FormatCell("3D 上下", stereo == 2, Modifier.weight(1f)) { c.setProjection(Projection.of(deg, true)) }
    }
    Spacer(Modifier.height(8.dp))
    Toggle("单眼看（3D 当 2D）", ui.mono.value) { c.setMono(!ui.mono.value) }
  } else {
    Note("平面片只有 2D")
  }
  Note("按标签判断的格式不对时在这里换，这部片下次直接用换过的。")
  Divider()
  Title("画面调节")
  Stepper("亮度", "%+.0f".format(ui.brightness.value * 100), ui.brightness.value, -0.3f..0.3f, 0.02f) {
    c.setBrightness(it)
  }
  Stepper("对比度", "%.0f%%".format(ui.contrast.value * 100), ui.contrast.value, 0.6f..1.6f, 0.05f) {
    c.setContrast(it)
  }
  Toggle("锐化", ui.sharpen.value) { c.setSharpen(!ui.sharpen.value) }
}

/** 开关行：名字在左，右边一个金色 / 灰色的小胶囊。 */
@Composable
private fun Toggle(label: String, on: Boolean, onClick: () -> Unit) {
  Row(
      Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 8.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    Text(label, color = Ink, fontSize = 14.sp)
    Spacer(Modifier.weight(1f))
    Box(
        Modifier.width(44.dp).height(24.dp).background(if (on) Accent else CellBg, RoundedCornerShape(12.dp)),
        contentAlignment = if (on) Alignment.CenterEnd else Alignment.CenterStart,
    ) {
      Box(Modifier.padding(3.dp).size(18.dp).background(if (on) OnAccent else Muted, CircleShape))
    }
  }
}

@Composable
private fun Title(text: String) {
  Text(text, color = Ink, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(vertical = 6.dp))
}

@Composable
private fun Note(text: String) {
  Text(text, color = Muted, fontSize = 13.sp, modifier = Modifier.padding(vertical = 4.dp))
}

@Composable
private fun Divider() {
  Box(Modifier.fillMaxWidth().padding(vertical = 8.dp).height(1.dp).background(Line))
}

@Composable
private fun Tab(label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
  Text(
      label,
      color = if (selected) Accent else Muted,
      fontSize = 15.sp,
      fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
      textAlign = TextAlign.Center,
      modifier = modifier.clickable(onClick = onClick).padding(vertical = 8.dp),
  )
}

@Composable
private fun ListRow(label: String, selected: Boolean, onClick: () -> Unit) {
  Row(
      Modifier.fillMaxWidth()
          .clickable(onClick = onClick)
          .background(if (selected) CellBg else Color.Transparent, RoundedCornerShape(10.dp))
          .padding(horizontal = 12.dp, vertical = 10.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    Text(label, color = if (selected) Accent else Ink, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
  }
}

@Composable
private fun Segment(label: String, selected: Boolean, onClick: () -> Unit) {
  Box(
      Modifier.clickable(onClick = onClick)
          .background(if (selected) Accent else CellBg, RoundedCornerShape(8.dp))
          .padding(horizontal = 9.dp, vertical = 6.dp),
      contentAlignment = Alignment.Center,
  ) {
    Text(label, color = if (selected) OnAccent else Ink, fontSize = 13.sp)
  }
}

@Composable
private fun FormatCell(label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
  Box(
      modifier
          .height(56.dp)
          .clickable(onClick = onClick)
          .background(CellBg, RoundedCornerShape(12.dp))
          .border(1.dp, if (selected) Accent else Color.Transparent, RoundedCornerShape(12.dp)),
      contentAlignment = Alignment.Center,
  ) {
    Text(label, color = if (selected) Accent else Ink, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
  }
}

/** Skybox 的滑块行：名字和数值在上，「－ 滑块 ＋」在下。 */
@Composable
private fun Stepper(
    label: String,
    value: String,
    current: Float,
    range: ClosedFloatingPointRange<Float>,
    step: Float,
    onChange: (Float) -> Unit,
) {
  Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
    Text(label, color = Ink, fontSize = 14.sp)
    Spacer(Modifier.weight(1f))
    Text(value, color = Ink, fontSize = 14.sp)
  }
  Row(verticalAlignment = Alignment.CenterVertically) {
    SmallSquare("－") { onChange((current - step).coerceIn(range.start, range.endInclusive)) }
    Slider(
        value = current.coerceIn(range.start, range.endInclusive),
        onValueChange = onChange,
        valueRange = range,
        colors =
            SliderDefaults.colors(
                thumbColor = Accent, activeTrackColor = Color(0x55FFFFFF), inactiveTrackColor = Color(0x30FFFFFF)),
        modifier = Modifier.weight(1f).padding(horizontal = 6.dp),
    )
    SmallSquare("＋") { onChange((current + step).coerceIn(range.start, range.endInclusive)) }
  }
}

@Composable
private fun SmallSquare(label: String, onClick: () -> Unit) {
  Box(
      Modifier.size(26.dp).border(1.dp, Dim, RoundedCornerShape(6.dp)).clickable(onClick = onClick),
      contentAlignment = Alignment.Center,
  ) {
    Text(label, color = Muted, fontSize = 13.sp)
  }
}

@Composable
private fun RoundIcon(glyph: Glyph, active: Boolean = false, onClick: () -> Unit) {
  Box(
      Modifier.size(60.dp)
          .background(if (active) Accent else BarBg, CircleShape)
          .border(2.dp, Color(0xFF3A3733), CircleShape)
          .clickable(onClick = onClick),
      contentAlignment = Alignment.Center,
  ) {
    GlyphIcon(glyph, 26.dp, if (active) OnAccent else Color.White)
  }
}

/** 控制条上的图标按钮：只有图标，选中（卡片开着）是白色，平时浅灰，不可用时更暗。 */
@Composable
private fun IconTap(
    glyph: Glyph,
    size: Dp = 30.dp,
    active: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
  val color = if (!enabled) Dim else if (active) Accent else Ink
  Box(
      Modifier.size(size + 16.dp).then(if (enabled) Modifier.clickable(onClick = onClick) else Modifier),
      contentAlignment = Alignment.Center,
  ) {
    GlyphIcon(glyph, size, color)
  }
}

enum class Glyph { Play, Pause, Previous, Next, Volume, Subtitle, Settings, Format, Close, List, Library }

/** 图标自己画：material-icons-core 里没有暂停、上一个 / 下一个、字幕这些。 */
@Composable
private fun GlyphIcon(glyph: Glyph, size: Dp, color: Color) {
  Canvas(Modifier.size(size)) { drawGlyph(glyph, color) }
}

private fun DrawScope.drawGlyph(glyph: Glyph, color: Color) {
  val w = size.width
  val h = size.height
  val stroke = Stroke(width = w * 0.09f, cap = StrokeCap.Round)
  fun tri(x0: Float, x1: Float, y0: Float = h * 0.12f, y1: Float = h * 0.88f) =
      Path().apply {
        moveTo(x0, y0)
        lineTo(x1, (y0 + y1) / 2)
        lineTo(x0, y1)
        close()
      }
  when (glyph) {
    Glyph.Play -> drawPath(tri(w * 0.22f, w * 0.88f), color)
    Glyph.Pause -> {
      drawRoundRect(color, Offset(w * 0.2f, h * 0.1f), Size(w * 0.2f, h * 0.8f), CornerRadius(w * 0.04f))
      drawRoundRect(color, Offset(w * 0.6f, h * 0.1f), Size(w * 0.2f, h * 0.8f), CornerRadius(w * 0.04f))
    }
    Glyph.Next -> {
      drawPath(tri(w * 0.18f, w * 0.72f, h * 0.18f, h * 0.82f), color)
      drawRect(color, Offset(w * 0.72f, h * 0.18f), Size(w * 0.11f, h * 0.64f))
    }
    Glyph.Previous -> {
      drawRect(color, Offset(w * 0.17f, h * 0.18f), Size(w * 0.11f, h * 0.64f))
      drawPath(
          Path().apply {
            moveTo(w * 0.82f, h * 0.18f)
            lineTo(w * 0.28f, h * 0.5f)
            lineTo(w * 0.82f, h * 0.82f)
            close()
          },
          color)
    }
    Glyph.Volume -> {
      drawPath(
          Path().apply {
            moveTo(w * 0.1f, h * 0.38f)
            lineTo(w * 0.3f, h * 0.38f)
            lineTo(w * 0.52f, h * 0.18f)
            lineTo(w * 0.52f, h * 0.82f)
            lineTo(w * 0.3f, h * 0.62f)
            lineTo(w * 0.1f, h * 0.62f)
            close()
          },
          color)
      drawArc(color, -45f, 90f, false, Offset(w * 0.42f, h * 0.32f), Size(w * 0.3f, h * 0.36f), style = stroke)
      drawArc(color, -45f, 90f, false, Offset(w * 0.38f, h * 0.18f), Size(w * 0.5f, h * 0.64f), style = stroke)
    }
    Glyph.Subtitle -> {
      drawRoundRect(color, Offset(w * 0.08f, h * 0.18f), Size(w * 0.84f, h * 0.64f), CornerRadius(w * 0.1f))
      val bg = Color(0xFF1B1A19)
      drawRect(bg, Offset(w * 0.2f, h * 0.42f), Size(w * 0.18f, h * 0.08f))
      drawRect(bg, Offset(w * 0.44f, h * 0.42f), Size(w * 0.36f, h * 0.08f))
      drawRect(bg, Offset(w * 0.2f, h * 0.6f), Size(w * 0.42f, h * 0.08f))
      drawRect(bg, Offset(w * 0.68f, h * 0.6f), Size(w * 0.12f, h * 0.08f))
    }
    Glyph.Settings -> {
      val c = Offset(w / 2, h / 2)
      for (i in 0 until 8) {
        val a = Math.toRadians(i * 45.0)
        val r0 = w * 0.3f
        val r1 = w * 0.46f
        drawLine(
            color,
            Offset(c.x + r0 * Math.cos(a).toFloat(), c.y + r0 * Math.sin(a).toFloat()),
            Offset(c.x + r1 * Math.cos(a).toFloat(), c.y + r1 * Math.sin(a).toFloat()),
            strokeWidth = w * 0.16f,
            cap = StrokeCap.Round)
      }
      drawCircle(color, w * 0.32f, c)
      drawCircle(Color(0xFF1B1A19), w * 0.13f, c)
    }
    Glyph.Format -> {
      // 立方体：六边形外框 + 中间三条线
      val cx = w / 2
      val top = h * 0.08f
      val bottom = h * 0.92f
      val l = w * 0.12f
      val r = w * 0.88f
      val upper = h * 0.3f
      val lower = h * 0.7f
      val mid = h * 0.5f
      drawPath(
          Path().apply {
            moveTo(cx, top)
            lineTo(r, upper)
            lineTo(r, lower)
            lineTo(cx, bottom)
            lineTo(l, lower)
            lineTo(l, upper)
            close()
          },
          color,
          style = stroke)
      drawLine(color, Offset(l, upper), Offset(cx, mid), strokeWidth = stroke.width, cap = StrokeCap.Round)
      drawLine(color, Offset(r, upper), Offset(cx, mid), strokeWidth = stroke.width, cap = StrokeCap.Round)
      drawLine(color, Offset(cx, mid), Offset(cx, bottom), strokeWidth = stroke.width, cap = StrokeCap.Round)
    }
    Glyph.Close -> {
      val s = Stroke(width = w * 0.13f, cap = StrokeCap.Round)
      drawLine(color, Offset(w * 0.22f, h * 0.22f), Offset(w * 0.78f, h * 0.78f), strokeWidth = s.width, cap = StrokeCap.Round)
      drawLine(color, Offset(w * 0.78f, h * 0.22f), Offset(w * 0.22f, h * 0.78f), strokeWidth = s.width, cap = StrokeCap.Round)
    }
    Glyph.Library -> {
      // 片库：2 × 2 的小方块（海报墙）
      val g = w * 0.1f
      val cell = (w * 0.76f - g) / 2
      for (r in 0..1) for (col in 0..1) {
        drawRoundRect(
            color,
            Offset(w * 0.12f + col * (cell + g), h * 0.12f + r * (cell + g)),
            Size(cell, cell),
            CornerRadius(w * 0.05f))
      }
    }
    Glyph.List -> {
      for (i in 0..2) {
        val y = h * (0.25f + i * 0.25f)
        drawLine(color, Offset(w * 0.15f, y), Offset(w * 0.85f, y), strokeWidth = w * 0.1f, cap = StrokeCap.Round)
      }
    }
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
                  fontSize = ui.subtitleSize.value.sp,
                  lineHeight = (ui.subtitleSize.value * 1.25f).sp,
                  shadow = Shadow(Color.Black, blurRadius = 8f),
              ),
          modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(bottom = 8.dp),
      )
    }
  }
}

/** VR 片放大缩小的范围（球半径的比例）：太大画面会贴脸变形，太小缩成一团。 */
const val VR_ZOOM_MIN = -0.4f
const val VR_ZOOM_MAX = 0.5f

/** 倍速档位（Skybox 是滑块，这里用一排档位更好点中）：0.5–2。 */
val SPEEDS = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 2.0f)

fun clock(ms: Long): String {
  val s = (ms / 1000).coerceAtLeast(0)
  return "%02d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60)
}
