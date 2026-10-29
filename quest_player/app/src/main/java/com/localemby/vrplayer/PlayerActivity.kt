package com.localemby.vrplayer

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.compose.ui.platform.ComposeView
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.text.CueGroup
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import com.meta.spatial.compose.ComposeFeature
import com.meta.spatial.compose.ComposeViewPanelRegistration
import com.meta.spatial.core.Entity
import com.meta.spatial.core.Pose
import com.meta.spatial.core.Quaternion
import com.meta.spatial.core.Query
import com.meta.spatial.core.SpatialFeature
import com.meta.spatial.core.Vector3
import com.meta.spatial.runtime.ReferenceSpace
import com.meta.spatial.runtime.StereoMode
import com.meta.spatial.toolkit.AppSystemActivity
import com.meta.spatial.toolkit.AvatarAttachment
import com.meta.spatial.toolkit.DpPerMeterDisplayOptions
import com.meta.spatial.toolkit.Equirect180ShapeOptions
import com.meta.spatial.toolkit.Equirect360ShapeOptions
import com.meta.spatial.toolkit.Grabbable
import com.meta.spatial.toolkit.GrabbableType
import com.meta.spatial.toolkit.Hittable
import com.meta.spatial.toolkit.MediaPanelRenderOptions
import com.meta.spatial.toolkit.MediaPanelSettings
import com.meta.spatial.toolkit.MeshCollision
import com.meta.spatial.toolkit.Panel
import com.meta.spatial.toolkit.PanelRegistration
import com.meta.spatial.toolkit.PixelDisplayOptions
import com.meta.spatial.toolkit.QuadShapeOptions
import com.meta.spatial.toolkit.Scale
import com.meta.spatial.toolkit.Transform
import com.meta.spatial.toolkit.UIPanelSettings
import com.meta.spatial.toolkit.VideoSurfacePanelRegistration
import com.meta.spatial.toolkit.Visible
import com.meta.spatial.vr.VRFeature
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * EmbyJav VR 试验播放器：EmbyJav（2D 面板 App）把一部片交过来，在头显里沉浸播放，进度报回 Emby。
 *
 * 2026-10-29 做的最小可用版，当晚实测能播、进度报回了 Emby（docs/Quest4XVR测试.md）。用户定：控制体验做到
 * Skybox / 4XVR 那样就替代它们（docs/client/quest_players.md），所以同一晚补了手柄按键、面板自动隐藏、字幕、倍速、
 * 平面屏幕距离和大小、画面上下转、记住每部片的投影。
 *
 * 画面走 VideoSurfacePanelRegistration：ExoPlayer 直接把画面交给系统合成层，不经过贴图采样，
 * 这是 8K 能流畅的前提（Meta 文档、PremiumMediaSample 的 DIRECT_TO_SURFACE）。
 * 位置摆放参考 PremiumMediaSample 的 placeInFrontOfHead（MIT 许可）。
 */
class PlayerActivity : AppSystemActivity() {
  private val scope = CoroutineScope(Dispatchers.Main)
  private val main = Handler(Looper.getMainLooper())
  private val ui = PlayerUiState()
  private lateinit var prefs: PlayerPrefs
  private lateinit var audio: AudioManager

  private var request: PlayRequest? = null
  private var reporter: EmbyReporter? = null
  private lateinit var player: ExoPlayer

  private var segmentIndex = 0
  private var projection = Projection.Dome180Sbs
  private var videoEntity: Entity? = null
  private var controlsEntity: Entity? = null
  private var overlayEntity: Entity? = null
  private var nextPanelId = 1000
  private var sceneReady = false
  private var tickJob: Job? = null
  private var hintJob: Job? = null

  /** 画面摆放的基准：摆正那一刻头的位置和水平朝向。上下转、拉近推远都相对它，不再读头（不然一转头画面就跟着跑）。 */
  private var anchor: Vector3? = null
  private var anchorForward = Vector3(0f, 0f, -1f)
  private var tiltDeg = 0f

  private var controlsVisible = true
  private var lastActivity = 0L
  private var speedIndex = 0

  /** 用户在这部片里把字幕关了：换段时不再自动打开。 */
  private var subtitlesOff = false
  private var subtitlePicked = false

  override fun registerFeatures(): List<SpatialFeature> = listOf(VRFeature(this), ComposeFeature())

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    prefs = PlayerPrefs(this)
    audio = getSystemService(AUDIO_SERVICE) as AudioManager
    player =
        ExoPlayer.Builder(this)
            // 高码率（8K 50–100 Mbps）走局域网：缓冲比默认大一些，拖动后能快点接上
            .setLoadControl(
                DefaultLoadControl.Builder().setBufferDurationsMs(15_000, 40_000, 1_500, 3_000).build())
            .build()
    player.addListener(
        object : Player.Listener {
          override fun onIsPlayingChanged(isPlaying: Boolean) {
            ui.playing.value = isPlaying
            reporter?.progress(player.currentPosition, paused = !isPlaying,
                event = if (isPlaying) "unpause" else "pause")
            // 暂停时面板一直显示（和 EmbyJav 播放页、4XVR 一样）
            if (!isPlaying) showControls() else touch()
          }

          override fun onPlaybackStateChanged(state: Int) {
            if (state == Player.STATE_ENDED) onSegmentEnded()
            ui.buffering.value = state == Player.STATE_BUFFERING
          }

          override fun onPlayerError(error: PlaybackException) {
            ui.message.value = "播放出错：${error.errorCodeName}"
            Log.w(TAG, "播放出错", error)
          }

          override fun onTracksChanged(tracks: Tracks) {
            if (!subtitlePicked && textGroups().isNotEmpty()) autoPickSubtitle()
          }

          override fun onCues(cueGroup: CueGroup) {
            ui.cue.value = cueGroup.cues.mapNotNull { it.text?.toString() }.joinToString("\n")
          }
        })
    // 手柄在帧循环里读，操作切回主线程（ExoPlayer 只能在创建它的线程上用）
    systemManager.registerSystem(ControllerInput { action -> main.post { onPad(action) } })
    handleIntent(intent)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    handleIntent(intent)
  }

  /** 收到 EmbyJav 交来的片：停掉正在播的（先报 Stopped），换成新的。 */
  private fun handleIntent(intent: Intent?) {
    val req =
        try {
          PlayRequest.parse(intent?.data)
        } catch (e: Exception) {
          Log.w(TAG, "读不懂交过来的参数：${e.javaClass.simpleName}")
          null
        }
    if (req == null || req.segments.isEmpty()) {
      if (request == null) ui.message.value = "请在 EmbyJav 的作品详情页点「EmbyJav VR（试验）」打开"
      return
    }
    reporter?.stop(player.currentPosition)
    request = req
    reporter = EmbyReporter(req)
    // 这部片以前在这里换过投影，就用换过的（标签判断不准的片不用每次再换）
    projection = prefs.projectionOf(req.title) ?: req.projection
    subtitlesOff = false
    speedIndex = 0
    player.setPlaybackSpeed(1f)
    ui.speed.value = speedLabel()
    ui.title.value = req.title
    ui.message.value = ""
    if (sceneReady) {
      showVideo()
      loadSegment(req.startIndex.coerceIn(0, req.segments.lastIndex), req.startTicks / 10_000)
    }
  }

  override fun onSceneReady() {
    super.onSceneReady()
    // LOCAL_FLOOR：长按 Meta 键重置朝向时，画面跟着回到正前方
    scene.setReferenceSpace(ReferenceSpace.LOCAL_FLOOR)
    controlsEntity = Entity.create(Panel(CONTROLS_PANEL), Transform(), Visible(true),
        Grabbable(type = GrabbableType.PIVOT_Y))
    // 字幕层不接射线，不然点画面时会点到它
    overlayEntity = Entity.create(Panel(OVERLAY_PANEL), Transform(), Visible(true), Scale(Vector3(1f)),
        Hittable(MeshCollision.NoCollision))
    sceneReady = true
    val req = request
    if (req != null) {
      showVideo()
      loadSegment(req.startIndex.coerceIn(0, req.segments.lastIndex), req.startTicks / 10_000)
    }
    // 头的位置要等第一帧以后才有，晚一点再摆一次
    scope.launch {
      delay(800)
      recenter()
    }
    startTicking()
  }

  override fun registerPanels(): List<PanelRegistration> =
      listOf(
          ComposeViewPanelRegistration(
              CONTROLS_PANEL,
              composeViewCreator = { _, ctx ->
                ComposeView(ctx).apply { setContent { ControlsPanel(ui, controls) } }
              },
              settingsCreator = {
                UIPanelSettings(
                    shape = QuadShapeOptions(width = 1.2f, height = 0.56f),
                    display = DpPerMeterDisplayOptions(),
                )
              },
          ),
          ComposeViewPanelRegistration(
              OVERLAY_PANEL,
              composeViewCreator = { _, ctx -> ComposeView(ctx).apply { setContent { SubtitleOverlay(ui) } } },
              settingsCreator = {
                UIPanelSettings(
                    shape = QuadShapeOptions(width = OVERLAY_WIDTH, height = 0.5f),
                    display = DpPerMeterDisplayOptions(),
                )
              },
          ),
      )

  /** 控制面板上的按钮。 */
  private val controls =
      object : PlayerControls {
        override fun togglePlay() {
          touch()
          if (player.isPlaying) player.pause() else player.play()
        }

        override fun seekBy(ms: Long) = seekTo(player.currentPosition + ms)

        override fun seekTo(ms: Long) {
          touch()
          player.seekTo(ms.coerceIn(0, maxOf(0, player.duration)))
          reporter?.progress(player.currentPosition, paused = !player.isPlaying)
        }

        override fun nextSegment() {
          touch()
          val req = request ?: return
          if (segmentIndex < req.segments.lastIndex) {
            reporter?.stop(player.currentPosition)
            loadSegment(segmentIndex + 1, 0)
          }
        }

        override fun cycleSpeed() {
          touch()
          speedIndex = (speedIndex + 1) % SPEEDS.size
          player.setPlaybackSpeed(SPEEDS[speedIndex])
          ui.speed.value = speedLabel()
        }

        override fun cycleSubtitle() {
          touch()
          val groups = textGroups()
          if (groups.isEmpty()) {
            hint("这部片没有字幕")
            return
          }
          val next = groups.indexOfFirst { it.isSelected } + 1
          val group = groups.getOrNull(next)
          subtitlesOff = group == null
          selectSubtitle(group)
        }

        override fun cycleProjection() {
          touch()
          projection = projection.next()
          request?.let { prefs.saveProjection(it.title, projection) }
          showVideo()
        }

        override fun recenter() {
          touch()
          this@PlayerActivity.recenter()
        }

        override fun tilt(degrees: Float) {
          touch()
          tiltDeg = (tiltDeg + degrees).coerceIn(-45f, 90f)
          layout()
        }

        override fun moveScreen(meters: Float) {
          touch()
          prefs.screenDistance = (prefs.screenDistance + meters).coerceIn(1.0f, 8.0f)
          layout()
          hint("距离 %.2f 米".format(prefs.screenDistance))
        }

        override fun scaleScreen(factor: Float) {
          touch()
          prefs.screenWidth = (prefs.screenWidth * factor).coerceIn(1.0f, 12.0f)
          layout()
          hint("屏幕宽 %.1f 米".format(prefs.screenWidth))
        }

        override fun exit() = exitToEmbyJav()

        override fun onActivity() = touch()
      }

  // ── 手柄 ────────────────────────────────────────────────────

  private fun onPad(action: PadAction) {
    when (action) {
      PadAction.PlayPause -> {
        controls.togglePlay()
        // 暂停时面板会自己出来；继续时面板藏着的话给个提示
        if (!controlsVisible) hint(if (player.playWhenReady) "继续" else "暂停")
      }
      PadAction.ToggleControls -> if (controlsVisible) hideControls() else showControls()
      PadAction.Wake -> if (!controlsVisible) showControls()
      PadAction.SeekBack, PadAction.SeekForward -> {
        val sign = if (action == PadAction.SeekBack) -1 else 1
        controls.seekBy(sign * 10_000L)
        if (!controlsVisible) hint("${if (sign < 0) "快退" else "快进"} 10 秒  ·  ${clock(player.currentPosition)}")
      }
      PadAction.VolumeUp, PadAction.VolumeDown -> {
        // 调系统媒体音量（和头显侧面的音量键一样），不是播放器音量：播放器音量最多 100%，系统音量小了就推不上去
        audio.adjustStreamVolume(
            AudioManager.STREAM_MUSIC,
            if (action == PadAction.VolumeUp) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER,
            0)
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        hint("音量 ${audio.getStreamVolume(AudioManager.STREAM_MUSIC) * 100 / max}%")
      }
    }
  }

  // ── 控制面板显示 / 隐藏 ──────────────────────────────────────────

  private fun touch() {
    lastActivity = SystemClock.uptimeMillis()
  }

  /** 叫出面板：摆到现在看的方向的前下方（转过头后不用回头找面板）。 */
  private fun showControls() {
    touch()
    if (controlsVisible) return
    controlsVisible = true
    headPose()?.let { head ->
      val dir = head.forward().normalize()
      val up = head.up().normalize()
      controlsEntity?.setComponent(
          Transform(Pose(head.t + dir * 1.0f - up * 0.45f, Quaternion.lookRotation(dir, up))))
    }
    controlsEntity?.setComponent(Visible(true))
  }

  private fun hideControls() {
    controlsVisible = false
    controlsEntity?.setComponent(Visible(false))
  }

  private fun hint(text: String) {
    ui.hint.value = text
    hintJob?.cancel()
    hintJob =
        scope.launch {
          delay(1500)
          ui.hint.value = ""
        }
  }

  // ── 字幕 ────────────────────────────────────────────────────

  private fun textGroups(): List<Tracks.Group> =
      player.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT && it.isSupported }

  /** 换段后第一次拿到轨道：有中文字幕就打开，没有就关着（和 EmbyJav 播放页一样中文优先）。 */
  private fun autoPickSubtitle() {
    subtitlePicked = true
    if (subtitlesOff) {
      selectSubtitle(null)
      return
    }
    val groups = textGroups()
    // 先找中文，再看 EmbyJav 标成默认的外挂字幕（它只把中文的标默认）；片子内嵌的「默认」轨多半是英文，不算
    val chinese = groups.firstOrNull { g ->
      val f = g.getTrackFormat(0)
      val lang = (f.language ?: "").lowercase()
      lang.startsWith("zh") || lang.startsWith("chi") || lang.startsWith("zho") ||
          (f.label ?: "").contains("中")
    }
    selectSubtitle(chinese)
  }

  private fun selectSubtitle(group: Tracks.Group?) {
    val b = player.trackSelectionParameters.buildUpon().clearOverridesOfType(C.TRACK_TYPE_TEXT)
    if (group == null) {
      b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
      ui.cue.value = ""
    } else {
      b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
          .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0))
    }
    player.trackSelectionParameters = b.build()
    ui.subtitle.value = if (group == null) "字幕：关" else "字幕：${subtitleLabel(group)}"
  }

  private fun subtitleLabel(group: Tracks.Group): String {
    val f = group.getTrackFormat(0)
    val name = f.label ?: f.language ?: "开"
    return if (name.length > 8) name.take(8) + "…" else name
  }

  // ── 画面 ────────────────────────────────────────────────────

  /** 按当前投影建视频面板。换投影时建一个新的面板，ExoPlayer 换到新面板的画面上。 */
  private fun showVideo() {
    val req = request ?: return
    val seg = req.segments.getOrNull(segmentIndex) ?: req.segments.first()
    val id = nextPanelId++
    val shape =
        when (projection) {
          Projection.Dome180Sbs, Projection.Dome180Tb -> Equirect180ShapeOptions(radius = 50f)
          Projection.Sphere360Sbs, Projection.Sphere360Tb -> Equirect360ShapeOptions(radius = 300f)
          // 平面：按默认宽度建，实际大小用 Scale 调（形状注册后改不了）
          Projection.Flat -> QuadShapeOptions(width = PlayerPrefs.DEFAULT_WIDTH, height = PlayerPrefs.DEFAULT_WIDTH / aspectOf(seg))
        }
    val stereo =
        when (projection) {
          Projection.Dome180Sbs, Projection.Sphere360Sbs -> StereoMode.LeftRight
          Projection.Dome180Tb, Projection.Sphere360Tb -> StereoMode.UpDown
          Projection.Flat -> StereoMode.None
        }
    registerPanel(
        VideoSurfacePanelRegistration(
            id,
            surfaceConsumer = { _, surface -> player.setVideoSurface(surface) },
            settingsCreator = {
              MediaPanelSettings(
                  shape = shape,
                  display =
                      PixelDisplayOptions(
                          width = if (seg.width > 0) seg.width else 3840,
                          height = if (seg.height > 0) seg.height else 1920,
                      ),
                  // 球面画在所有面板后面，控制面板才不会被挡住
                  rendering =
                      MediaPanelRenderOptions(
                          stereoMode = stereo, zIndex = if (projection == Projection.Flat) 0 else -1),
              )
            },
        ))
    videoEntity?.destroy()
    videoEntity = Entity.create(Panel(id), Transform(), Visible(true), Scale(Vector3(1f)))
    ui.projection.value = projection.label
    ui.flat.value = projection == Projection.Flat
    if (anchor == null) recenter() else layout()
  }

  private fun aspectOf(seg: PlayRequest.Segment): Float =
      if (seg.width > 0 && seg.height > 0) seg.width.toFloat() / seg.height else 16f / 9f

  /**
   * 摆正：以现在头的位置和水平朝向为基准。抬头或低头超过 25°（躺着、靠着看）时，画面跟着转到看的方向，
   * 不然只看水平朝向（坐着时稍微低头不该把画面也压下去）。
   */
  private fun recenter() {
    val head = headPose() ?: return
    val look = head.forward().normalize()
    val flat = Vector3(look.x, 0f, look.z)
    anchorForward = if (flat.length() > 0.01f) flat.normalize() else anchorForward
    anchor = head.t
    val pitch = Math.toDegrees(asin(look.y.coerceIn(-1f, 1f).toDouble())).toFloat()
    tiltDeg = if (abs(pitch) > 25f) (pitch / 5f).roundToInt() * 5f else 0f
    layout()
  }

  /** 按基准、上下转的角度、平面屏幕的距离和大小，摆画面、字幕层、控制面板。 */
  private fun layout() {
    val center = anchor ?: return
    val t = Math.toRadians(tiltDeg.toDouble())
    val worldUp = Vector3(0f, 1f, 0f)
    val f = anchorForward
    val dir = (f * cos(t).toFloat() + worldUp * sin(t).toFloat()).normalize()
    val up = (worldUp * cos(t).toFloat() - f * sin(t).toFloat()).normalize()
    val rot = Quaternion.lookRotation(dir, up)

    if (projection == Projection.Flat) {
      val distance = prefs.screenDistance
      val width = prefs.screenWidth
      val seg = request?.segments?.getOrNull(segmentIndex)
      val height = width / (seg?.let { aspectOf(it) } ?: (16f / 9f))
      videoEntity?.setComponent(Transform(Pose(center + dir * distance, rot)))
      videoEntity?.setComponent(Scale(Vector3(width / PlayerPrefs.DEFAULT_WIDTH)))
      // 字幕贴在屏幕下部、略靠前；跟着距离缩放，看起来大小不变
      val d = distance - 0.05f
      overlayEntity?.setComponent(Transform(Pose(center + dir * d - up * (height * 0.36f), rot)))
      overlayEntity?.setComponent(Scale(Vector3(d / OVERLAY_DISTANCE)))
    } else {
      // 球面以头为中心
      videoEntity?.setComponent(Transform(Pose(center, rot)))
      overlayEntity?.setComponent(
          Transform(Pose(center + dir * OVERLAY_DISTANCE - up * 0.42f, rot)))
      overlayEntity?.setComponent(Scale(Vector3(1f)))
    }
    controlsEntity?.setComponent(Transform(Pose(center + dir * 1.0f - up * 0.55f, rot)))
  }

  private fun loadSegment(index: Int, startMs: Long) {
    val req = request ?: return
    val seg = req.segments[index]
    segmentIndex = index
    ui.segment.value = if (req.segments.size > 1) "第 ${index + 1} / ${req.segments.size} 段" else ""
    ui.hasNext.value = index < req.segments.lastIndex
    ui.cue.value = ""
    subtitlePicked = false
    val item =
        MediaItem.Builder()
            .setUri(Uri.parse(seg.url))
            .setSubtitleConfigurations(
                seg.subtitles.map { s ->
                  MediaItem.SubtitleConfiguration.Builder(Uri.parse(s.url))
                      .setMimeType(subtitleMime(s.url))
                      .setLanguage(s.language.ifEmpty { null })
                      .setLabel(s.label.ifEmpty { null })
                      .setSelectionFlags(if (s.chinese) C.SELECTION_FLAG_DEFAULT else 0)
                      .build()
                })
            .build()
    player.setMediaItem(item, startMs)
    player.prepare()
    player.play()
    reporter?.start(seg, startMs)
    touch()
  }

  /** Emby 字幕流地址的扩展名就是格式（EmbyClient 拼的 `Stream.srt` 这类）。 */
  private fun subtitleMime(url: String): String =
      when (Uri.parse(url).path.orEmpty().substringAfterLast('.').lowercase()) {
        "ass", "ssa" -> MimeTypes.TEXT_SSA
        "vtt" -> MimeTypes.TEXT_VTT
        else -> MimeTypes.APPLICATION_SUBRIP
      }

  /** 一段播完：报 Stopped（位置 = 结尾，Emby 据此标已看），有下一段就接着播。 */
  private fun onSegmentEnded() {
    val req = request ?: return
    reporter?.stop(player.duration.coerceAtLeast(0))
    if (segmentIndex < req.segments.lastIndex) {
      loadSegment(segmentIndex + 1, 0)
    } else {
      ui.message.value = "播完了"
    }
  }

  /** 每半秒刷新界面上的时间、看要不要藏面板；每 10 秒报一次进度（和客户端 PlaybackSession 一样的间隔）。 */
  private fun startTicking() {
    tickJob?.cancel()
    tickJob =
        scope.launch {
          var n = 0
          while (isActive) {
            ui.positionMs.value = player.currentPosition
            ui.durationMs.value = player.duration.coerceAtLeast(0)
            if (++n % 20 == 0 && player.isPlaying) {
              reporter?.progress(player.currentPosition, paused = false)
            }
            // 播放中 5 秒没碰面板就藏起来（4XVR、Skybox 都这样），暂停时不藏
            if (controlsVisible && player.isPlaying &&
                SystemClock.uptimeMillis() - lastActivity > HIDE_AFTER_MS) {
              hideControls()
            }
            delay(500)
          }
        }
  }

  private fun headPose(): Pose? =
      try {
        Query.where { has(AvatarAttachment.id) }
            .filter { isLocal() and by(AvatarAttachment.typeData).isEqualTo("head") }
            .eval()
            .firstOrNull()
            ?.getComponent<Transform>()
            ?.transform
      } catch (e: Exception) {
        null
      }

  private fun speedLabel(): String = "${SPEEDS[speedIndex]}x"

  /** 退出：报 Stopped，回到 EmbyJav。EmbyJav 回来后会重新从 Emby 读进度（Emby 是唯一数据源）。 */
  private fun exitToEmbyJav() {
    player.pause()
    reporter?.stop(player.currentPosition)
    reporter?.flush()
    packageManager.getLaunchIntentForPackage(EMBYJAV_PACKAGE)?.let { startActivity(it) }
    finishAndRemoveTask()
  }

  override fun onSpatialShutdown() {
    // 用户直接从系统菜单关掉时也要报 Stopped，不然 Emby 一直显示「正在播放」
    reporter?.stop(player.currentPosition)
    reporter?.flush()
    tickJob?.cancel()
    player.release()
    super.onSpatialShutdown()
  }

  companion object {
    private const val TAG = "EmbyJavVr"
    private const val CONTROLS_PANEL = 1
    private const val OVERLAY_PANEL = 2
    private const val OVERLAY_WIDTH = 1.6f

    /** 球面片的字幕放在多远（米）：太近看着累，太远字小。平面片贴在屏幕上，按这个距离折算缩放。 */
    private const val OVERLAY_DISTANCE = 2.0f
    private const val HIDE_AFTER_MS = 5_000L
    private const val EMBYJAV_PACKAGE = "com.localemby.localemby"

    /** 倍速档位：点一下换下一档，从 1.0 开始。 */
    private val SPEEDS = floatArrayOf(1.0f, 1.25f, 1.5f, 2.0f, 0.5f, 0.75f)
  }
}
