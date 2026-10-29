package com.localemby.vrplayer

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.BatteryManager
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
import androidx.media3.exoplayer.SeekParameters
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
import com.meta.spatial.vr.LocomotionSystem
import com.meta.spatial.vr.VRFeature
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.cos
import kotlin.math.exp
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
 * 4XVR 那样就替代它（docs/client/quest_players.md）。第一版控制用户试了觉得「只是可用」（面板排布乱、
 * 摇杆右推画面也跟着转、面板显隐要靠扳机、要能握持键拖画面），同一晚照 4XVR 安装包里的操作引导重做手柄（ControllerInput）；
 * 照 4XVR 布局文件排的面板用户还是觉得大小、排布不合适，又照 Skybox 的截图重做了面板（ControlsPanel）：
 * 控制条、上方圆钮、弹出卡片是三块各自贴边大小的面板，射线落在空白处就是真的没点到面板，扳机才能收起面板。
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
  private var barEntity: Entity? = null
  private var buttonsEntity: Entity? = null
  private var cardEntity: Entity? = null
  private var overlayEntity: Entity? = null

  /** 控制面板这一组摆在哪：控制条中心和朝向（右、上）。弹出卡片按它算位置。 */
  private var barCenter = Vector3(0f)
  private var barRight = Vector3(1f, 0f, 0f)
  private var barUp = Vector3(0f, 1f, 0f)
  private var barRot = Quaternion()
  private var barForward = Vector3(0f, 0f, -1f)
  private var nextPanelId = 1000
  private var sceneReady = false
  private var tickJob: Job? = null
  private var hintJob: Job? = null
  private var seekJob: Job? = null

  /** 摇杆快进还没真的跳过去的目标位置（ms）；有它时进度条显示它，不显示播放器的位置。 */
  private var pendingSeek: Long? = null

  /** 画面摆放的基准：摆正那一刻头的位置和水平朝向。上下转、拉近推远、拖动都相对它，不再读头（不然一转头画面就跟着跑）。 */
  private var anchor: Vector3? = null
  private var anchorForward = Vector3(0f, 0f, -1f)
  private var tiltDeg = 0f

  private var controlsVisible = true
  private var lastActivity = 0L

  /** 射线最近一次在面板上按下的时间：扳机这一下点到了面板，就不收起面板。 */
  private var lastPressMs = 0L

  /** 面板藏着时按一次 B 提示、两秒内再按才退出，免得误按就退出。 */
  private var backArmedUntil = 0L

  /** 用户在这部片里把字幕关了：换段时不再自动打开。 */
  private var subtitlesOff = false
  private var subtitlePicked = false

  override fun registerFeatures(): List<SpatialFeature> = listOf(VRFeature(this), ComposeFeature())

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    prefs = PlayerPrefs(this)
    audio = getSystemService(AUDIO_SERVICE) as AudioManager
    ui.screenDistance.value = prefs.screenDistance
    ui.screenWidth.value = prefs.screenWidth
    ui.vrZoom.value = prefs.vrZoom
    ui.subtitleSize.value = prefs.subtitleSize
    refreshVolume()
    player =
        ExoPlayer.Builder(this)
            // 高码率（8K 50–100 Mbps）走局域网：缓冲上限比默认大，跳转后攒 0.5 秒就开播（默认 2.5 秒，
            // 用户觉得摇杆快进后「顿一下」，Skybox 是无缝接上的）
            .setLoadControl(
                DefaultLoadControl.Builder().setBufferDurationsMs(15_000, 40_000, 500, 1_000).build())
            .build()
    // 跳到最近的关键帧，不解码到精确位置：快进快退 10 秒差一两秒没关系，换来跳转快得多
    player.setSeekParameters(SeekParameters.CLOSEST_SYNC)
    player.addListener(
        object : Player.Listener {
          // 播放按钮跟「要不要播」走，不跟「正在出画面」走：跳转缓冲时 isPlaying 会短暂变 false，按钮就闪成播放
          override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            ui.playing.value = playWhenReady
          }

          override fun onIsPlayingChanged(isPlaying: Boolean) {
            reporter?.progress(player.currentPosition, paused = !isPlaying,
                event = if (isPlaying) "unpause" else "pause")
            touch()
          }

          override fun onPlaybackStateChanged(state: Int) {
            if (state == Player.STATE_ENDED) onSegmentEnded()
          }

          override fun onPlayerError(error: PlaybackException) {
            ui.message.value = "播放出错：${error.errorCodeName}"
            Log.w(TAG, "播放出错", error)
            showControls()
          }

          override fun onTracksChanged(tracks: Tracks) {
            if (!subtitlePicked && textGroups().isNotEmpty()) autoPickSubtitle()
            refreshTrackLists()
          }

          override fun onCues(cueGroup: CueGroup) {
            ui.cue.value = cueGroup.cues.mapNotNull { it.text?.toString() }.joinToString("\n")
          }
        })
    // 手柄在帧循环里读，操作切回主线程（ExoPlayer 只能在创建它的线程上用）
    systemManager.registerSystem(
        ControllerInput(
            onAction = { action -> main.post { onPad(action) } },
            onDrag =
                object : PadDrag {
                  override fun dragStart() {
                    main.post { touch() }
                  }

                  override fun drag(yawDeg: Float, pitchDeg: Float) {
                    main.post { dragView(yawDeg, pitchDeg) }
                  }

                  override fun dragEnd() {}
                },
            onZoom =
                object : PadZoom {
                  override fun zoom(seconds: Float) {
                    main.post { zoomBy(seconds) }
                  }

                  override fun zoomEnd() {
                    main.post { zoomEnd() }
                  }
                },
        ))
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
    player.setPlaybackSpeed(1f)
    ui.speed.value = 1f
    ui.title.value = req.title
    ui.message.value = ""
    ui.segments.value =
        if (req.segments.size > 1) List(req.segments.size) { "第 ${it + 1} 段" } else listOf(req.title)
    if (sceneReady) {
      showVideo()
      loadSegment(req.startIndex.coerceIn(0, req.segments.lastIndex), req.startTicks / 10_000)
    }
  }

  override fun onSceneReady() {
    super.onSceneReady()
    // LOCAL_FLOOR：长按 Meta 键重置朝向时，画面跟着回到正前方
    scene.setReferenceSpace(ReferenceSpace.LOCAL_FLOOR)
    // VRFeature 自带「摇杆转视角 / 瞬移 / 平移」，看片用不上，还和摇杆快进、缩放抢（2026-10-29 用户：右推摇杆画面和进度一起动）。
    // 整个去掉，不只是 enableLocomotion(false)：文档没写它关掉了哪些，摇杆上下的瞬移瞄准可能还在
    try {
      systemManager.unregisterSystem(LocomotionSystem::class)
      Log.i(TAG, "已去掉摇杆移动")
    } catch (e: Exception) {
      Log.w(TAG, "去不掉摇杆移动：${e.javaClass.simpleName}")
    }
    barEntity = Entity.create(Panel(BAR_PANEL), Transform(), Visible(true))
    buttonsEntity = Entity.create(Panel(BUTTONS_PANEL), Transform(), Visible(true))
    cardEntity = Entity.create(Panel(CARD_PANEL), Transform(), Visible(false))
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
          uiPanel(BAR_PANEL, BAR_WIDTH_DP, BAR_HEIGHT_DP) { ControlBar(ui, controls) },
          uiPanel(BUTTONS_PANEL, BUTTONS_WIDTH_DP, BUTTONS_HEIGHT_DP) { RoundButtons(ui, controls) },
          uiPanel(CARD_PANEL, CARD_WIDTH_DP, CARD_HEIGHT_DP) { PopupCard(ui, controls) },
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

  /** 一块控制面板：按 dp 设计，按 [PANEL_DP_PER_METER] 换成米。 */
  private fun uiPanel(id: Int, widthDp: Int, heightDp: Int, content: @androidx.compose.runtime.Composable () -> Unit) =
      ComposeViewPanelRegistration(
          id,
          composeViewCreator = { _, ctx -> ComposeView(ctx).apply { setContent { content() } } },
          settingsCreator = {
            UIPanelSettings(
                shape = QuadShapeOptions(width = widthDp / PANEL_DP_PER_METER, height = heightDp / PANEL_DP_PER_METER),
                display = DpPerMeterDisplayOptions(dpPerMeter = PANEL_DP_PER_METER),
            )
          },
      )

  /** 控制面板上的按钮。 */
  private val controls =
      object : PlayerControls {
        override fun togglePlay() {
          touch()
          if (player.playWhenReady) player.pause() else player.play()
        }

        override fun seekTo(ms: Long) {
          touch()
          player.seekTo(ms.coerceIn(0, maxOf(0, player.duration)))
          reporter?.progress(player.currentPosition, paused = !player.isPlaying)
        }

        override fun playSegment(index: Int) {
          touch()
          val req = request ?: return
          if (index !in req.segments.indices || index == segmentIndex) return
          reporter?.stop(player.currentPosition)
          loadSegment(index, 0)
        }

        override fun setSpeed(speed: Float) {
          touch()
          player.setPlaybackSpeed(speed)
          ui.speed.value = speed
        }

        override fun selectSubtitle(index: Int) {
          touch()
          val group = textGroups().getOrNull(index)
          subtitlesOff = group == null
          selectSubtitleGroup(group)
        }

        override fun setSubtitleSize(sp: Float) {
          touch()
          prefs.subtitleSize = sp
          ui.subtitleSize.value = sp
        }

        override fun selectAudio(index: Int) {
          touch()
          val group = audioGroups().getOrNull(index) ?: return
          player.trackSelectionParameters =
              player.trackSelectionParameters
                  .buildUpon()
                  .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0))
                  .build()
          ui.audioSelected.value = index
        }

        override fun setProjection(p: Projection) {
          touch()
          if (p == projection) return
          projection = p
          request?.let { prefs.saveProjection(it.title, projection) }
          showVideo()
        }

        override fun setVolume(fraction: Float) {
          touch()
          val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
          audio.setStreamVolume(AudioManager.STREAM_MUSIC, (fraction.coerceIn(0f, 1f) * max).roundToInt(), 0)
          refreshVolume()
        }

        override fun setScreenDistance(meters: Float) {
          touch()
          prefs.screenDistance = meters
          ui.screenDistance.value = meters
          layout()
        }

        override fun setScreenWidth(meters: Float) {
          touch()
          prefs.screenWidth = meters
          ui.screenWidth.value = meters
          Log.i(TAG, "屏幕宽 $meters")
          layout()
        }

        override fun setTilt(degrees: Float) {
          touch()
          tiltDeg = degrees
          ui.tilt.value = degrees
          layout()
        }

        override fun setVrZoom(zoom: Float) {
          touch()
          prefs.vrZoom = zoom.coerceIn(VR_ZOOM_MIN, VR_ZOOM_MAX)
          ui.vrZoom.value = prefs.vrZoom
          Log.i(TAG, "VR 缩放 ${prefs.vrZoom}")
          layout()
        }

        override fun resetView() {
          touch()
          Log.i(TAG, "重置视角")
          recenter()
          hint("视角已重置")
        }

        override fun resetScreen() {
          setScreenDistance(PlayerPrefs.DEFAULT_DISTANCE)
          setScreenWidth(PlayerPrefs.DEFAULT_WIDTH)
          setVrZoom(0f)
          recenter()
        }

        override fun openSub(p: SubPanel) {
          touch()
          ui.sub.value = if (ui.sub.value == p) SubPanel.None else p
          placeCard()
        }

        override fun exit() = exitToEmbyJav()

        override fun onPress() {
          lastPressMs = SystemClock.uptimeMillis()
          touch()
        }
      }

  // ── 手柄 ────────────────────────────────────────────────────

  private fun onPad(action: PadAction) {
    // 查手柄问题用（「放大闪一下」这类，要知道到底触发了什么），不含令牌和地址
    Log.i(TAG, "手柄 $action")
    when (action) {
      PadAction.Trigger -> {
        // 面板藏着：叫出来。面板开着：等一下看这一下有没有点到面板（面板的按下事件和手柄按键不是同一时刻到），
        // 没点到就收起（4XVR、Skybox 都是扳机管面板显隐）
        if (!controlsVisible) {
          showControls()
        } else {
          val pressedAt = SystemClock.uptimeMillis()
          main.postDelayed({ if (controlsVisible && lastPressMs < pressedAt - 200) hideControls() }, 180)
        }
      }
      PadAction.PlayPause -> {
        controls.togglePlay()
        if (!controlsVisible) hint(if (player.playWhenReady) "继续" else "暂停")
      }
      PadAction.Back -> back()
      PadAction.SeekBack, PadAction.SeekForward -> stickSeek(if (action == PadAction.SeekBack) -1 else 1)
    }
  }

  /**
   * 摇杆快进快退：连推几下、按住连发都先只累加目标，停手 0.25 秒后才真的跳一次。
   * 每推一下就跳一次的话，按住时一秒跳好几次，每次都要重新缓冲，画面一卡一卡的。
   */
  private fun stickSeek(sign: Int) {
    touch()
    val dur = player.duration.coerceAtLeast(0)
    val target = ((pendingSeek ?: player.currentPosition) + sign * 10_000L).coerceIn(0, dur)
    pendingSeek = target
    ui.positionMs.value = target
    if (!controlsVisible) hint("${if (sign < 0) "快退" else "快进"}  ·  ${clock(target)}")
    seekJob?.cancel()
    seekJob =
        scope.launch {
          delay(250)
          pendingSeek = null
          controls.seekTo(target)
        }
  }

  /**
   * 摇杆前后无级放大缩小，平面片、VR 片都是（Skybox 一样，用户 2026-10-29 确认）。按住期间每帧调一次，
   * 只改内存里的值、重新摆画面；松手（[zoomEnd]）才存进本机设置，免得一秒写几十次。
   */
  private fun zoomBy(seconds: Float) {
    touch()
    if (projection == Projection.Flat) {
      // 按比例变：大屏、小屏推一样久看起来变化一样快
      val w = (ui.screenWidth.value * exp(FLAT_ZOOM_PER_SECOND * seconds)).coerceIn(1f, 12f)
      ui.screenWidth.value = w
      hint("屏幕宽 %.1f 米".format(w))
    } else {
      val z = (ui.vrZoom.value + VR_ZOOM_PER_SECOND * seconds).coerceIn(VR_ZOOM_MIN, VR_ZOOM_MAX)
      ui.vrZoom.value = z
      hint("大小 %+.0f".format(z * 100))
    }
    layout()
  }

  private fun zoomEnd() {
    prefs.screenWidth = ui.screenWidth.value
    prefs.vrZoom = ui.vrZoom.value
    Log.i(TAG, "缩放结束：屏幕宽 ${prefs.screenWidth}，VR 缩放 ${prefs.vrZoom}")
  }

  /** B / Y：先收子面板，再收面板，面板藏着时按两次退出。 */
  private fun back() {
    when {
      ui.sub.value != SubPanel.None -> {
        ui.sub.value = SubPanel.None
        touch()
      }
      controlsVisible -> hideControls()
      SystemClock.uptimeMillis() < backArmedUntil -> exitToEmbyJav()
      else -> {
        backArmedUntil = SystemClock.uptimeMillis() + 2000
        hint("再按一次 B 退出")
      }
    }
  }

  /** 握持键拖动：画面（连同字幕、面板）绕头转，手柄转多少画面转多少。 */
  private fun dragView(yawDeg: Float, pitchDeg: Float) {
    if (anchor == null) return
    touch()
    val a = Math.toRadians((ControllerInput.yawOf(anchorForward) + yawDeg).toDouble())
    anchorForward = Vector3(sin(a).toFloat(), 0f, cos(a).toFloat())
    tiltDeg = (tiltDeg + pitchDeg).coerceIn(-45f, 90f)
    ui.tilt.value = tiltDeg
    layout()
  }

  // ── 控制面板显示 / 隐藏 ──────────────────────────────────────────

  private fun touch() {
    lastActivity = SystemClock.uptimeMillis()
  }

  /** 叫出面板：摆到现在看的方向（转过头后不用回头找面板），只取水平朝向，和 Skybox 一样不跟着歪头。 */
  private fun showControls() {
    touch()
    if (controlsVisible) return
    controlsVisible = true
    headPose()?.let { head ->
      val look = head.forward().normalize()
      val flat = Vector3(look.x, 0f, look.z)
      if (flat.length() > 0.01f) placeControls(head.t, flat.normalize(), Vector3(0f, 1f, 0f))
    }
    barEntity?.setComponent(Visible(true))
    buttonsEntity?.setComponent(Visible(true))
    placeCard()
  }

  private fun hideControls() {
    controlsVisible = false
    ui.sub.value = SubPanel.None
    barEntity?.setComponent(Visible(false))
    buttonsEntity?.setComponent(Visible(false))
    cardEntity?.setComponent(Visible(false))
  }

  /**
   * 摆控制面板这一组：控制条在视线前 [CONTROLS_DISTANCE] 米、往下 [CONTROLS_DROP_DEG]°（Skybox 截图里控制条在视线略下），
   * 圆钮在控制条上方，弹出卡片见 [placeCard]。[dir] / [up] 是视线方向和它的「上」。
   */
  private fun placeControls(eye: Vector3, dir: Vector3, up: Vector3) {
    val drop = Math.toRadians(CONTROLS_DROP_DEG.toDouble())
    val toBar = (dir * cos(drop).toFloat() - up * sin(drop).toFloat()).normalize()
    val barUpVec = (up * cos(drop).toFloat() + dir * sin(drop).toFloat()).normalize()
    barCenter = eye + toBar * CONTROLS_DISTANCE
    barUp = barUpVec
    barRight = barUpVec.cross(toBar).normalize()
    barRot = Quaternion.lookRotation(toBar, barUpVec)
    barForward = toBar
    barEntity?.setComponent(Transform(Pose(barCenter, barRot)))
    // 控制条面板上 150dp 是条本身，下面 50dp 是时间电量小条；圆钮在条的上沿再往上 14dp
    val barTop = barCenter + barUp * m(BAR_HEIGHT_DP / 2f)
    buttonsEntity?.setComponent(Transform(Pose(barTop + barUp * m(14f + BUTTONS_HEIGHT_DP / 2f), barRot)))
    placeCard()
  }

  /** 弹出卡片摆在打开它的图标上方：音量、字幕在左，设置、格式在右，分段在中间圆钮上面。略靠前一点，盖在圆钮前面。 */
  private fun placeCard() {
    val sub = ui.sub.value
    if (sub == SubPanel.None || !controlsVisible) {
      cardEntity?.setComponent(Visible(false))
      return
    }
    val barTop = barCenter + barUp * m(BAR_HEIGHT_DP / 2f)
    val x =
        when (sub) {
          SubPanel.Volume, SubPanel.Subtitle -> -(BAR_WIDTH_DP - CARD_WIDTH_DP) / 2f + 10f
          SubPanel.Settings, SubPanel.Format -> (BAR_WIDTH_DP - CARD_WIDTH_DP) / 2f - 10f
          else -> 0f
        }
    // 卡片内容贴卡片面板的底边；分段卡片要让开圆钮
    val lift = if (sub == SubPanel.Segments) 14f + BUTTONS_HEIGHT_DP + 10f else 6f
    val center = barTop + barUp * m(lift + CARD_HEIGHT_DP / 2f) + barRight * m(x)
    cardEntity?.setComponent(Transform(Pose(center - barForward * 0.01f, barRot)))
    cardEntity?.setComponent(Visible(true))
  }

  /** dp 换成米。 */
  private fun m(dp: Float): Float = dp / PANEL_DP_PER_METER

  private fun hint(text: String) {
    ui.hint.value = text
    hintJob?.cancel()
    hintJob =
        scope.launch {
          delay(1500)
          ui.hint.value = ""
        }
  }

  private fun refreshVolume() {
    val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
    ui.volume.value = audio.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() / max
  }

  // ── 字幕、音轨 ────────────────────────────────────────────────

  private fun textGroups(): List<Tracks.Group> =
      player.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT && it.isSupported }

  private fun audioGroups(): List<Tracks.Group> =
      player.currentTracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO && it.isSupported }

  /** 轨道变了（换段、加载完外挂字幕）：刷新子面板里的字幕、音轨列表和选中项。 */
  private fun refreshTrackLists() {
    val texts = textGroups()
    ui.subtitleTracks.value = texts.mapIndexed { i, g -> trackLabel(g, "字幕 ${i + 1}") }
    ui.subtitleSelected.value = texts.indexOfFirst { it.isSelected }
    val audios = audioGroups()
    // 只有一条音轨时不列，面板上说「只有一条音轨」
    ui.audioTracks.value = if (audios.size > 1) audios.mapIndexed { i, g -> trackLabel(g, "音轨 ${i + 1}") } else emptyList()
    ui.audioSelected.value = audios.indexOfFirst { it.isSelected }.coerceAtLeast(0)
  }

  /** 换段后第一次拿到轨道：有中文字幕就打开，没有就关着（和 EmbyJav 播放页一样中文优先）。 */
  private fun autoPickSubtitle() {
    subtitlePicked = true
    if (subtitlesOff) {
      selectSubtitleGroup(null)
      return
    }
    // 只认中文；片子内嵌的「默认」轨多半是英文，不算
    val chinese = textGroups().firstOrNull { g ->
      val f = g.getTrackFormat(0)
      val lang = (f.language ?: "").lowercase()
      lang.startsWith("zh") || lang.startsWith("chi") || lang.startsWith("zho") ||
          (f.label ?: "").contains("中")
    }
    selectSubtitleGroup(chinese)
  }

  private fun selectSubtitleGroup(group: Tracks.Group?) {
    val b = player.trackSelectionParameters.buildUpon().clearOverridesOfType(C.TRACK_TYPE_TEXT)
    if (group == null) {
      b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
      ui.cue.value = ""
    } else {
      b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
          .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, 0))
    }
    player.trackSelectionParameters = b.build()
    ui.subtitleSelected.value = textGroups().indexOf(group)
  }

  private fun trackLabel(group: Tracks.Group, fallback: String): String {
    val f = group.getTrackFormat(0)
    val name = f.label ?: f.language ?: fallback
    return if (name.length > 10) name.take(10) + "…" else name
  }

  // ── 画面 ────────────────────────────────────────────────────

  /** 按当前投影建视频面板。换投影时建一个新的面板，ExoPlayer 换到新面板的画面上。 */
  private fun showVideo() {
    val req = request ?: return
    val seg = req.segments.getOrNull(segmentIndex) ?: req.segments.first()
    val id = nextPanelId++
    val shape =
        when (projection) {
          Projection.Dome180Sbs, Projection.Dome180Tb -> Equirect180ShapeOptions(radius = DOME_RADIUS)
          Projection.Sphere360Sbs, Projection.Sphere360Tb -> Equirect360ShapeOptions(radius = SPHERE_RADIUS)
          // 平面：按默认宽度建，实际大小用 Scale 调（形状注册后改不了）
          Projection.Flat ->
              QuadShapeOptions(width = PlayerPrefs.DEFAULT_WIDTH, height = PlayerPrefs.DEFAULT_WIDTH / aspectOf(seg))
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
                  // 画面是直接交给合成层的一层，层和层按 zIndex 叠，不按远近：放在所有面板后面，
                  // 字幕、控制条才不会被挡住。平面片以前是 0，字幕层虽然在屏幕前 5 厘米，还是被屏幕盖住（2026-10-29 用户实测）
                  rendering = MediaPanelRenderOptions(stereoMode = stereo, zIndex = -1),
              )
            },
        ))
    videoEntity?.destroy()
    // 画面不接射线：扳机点在画面上是「收起面板」，不能被画面挡掉
    videoEntity =
        Entity.create(Panel(id), Transform(), Visible(true), Scale(Vector3(1f)), Hittable(MeshCollision.NoCollision))
    ui.projection.value = projection
    if (anchor == null) recenter() else layout()
  }

  private fun aspectOf(seg: PlayRequest.Segment): Float =
      if (seg.width > 0 && seg.height > 0) seg.width.toFloat() / seg.height else 16f / 9f

  /** 摆正：以现在头的位置和水平朝向为基准，角度归零（躺着看用系统的长按 Meta 键重置，4XVR 也交给系统了）。 */
  private fun recenter() {
    val head = headPose() ?: return
    val look = head.forward().normalize()
    val flat = Vector3(look.x, 0f, look.z)
    anchorForward = if (flat.length() > 0.01f) flat.normalize() else anchorForward
    anchor = head.t
    tiltDeg = 0f
    ui.tilt.value = 0f
    layout()
  }

  /** 按基准、上下角度、平面屏幕的距离和大小，摆画面、字幕层、控制面板。 */
  private fun layout() {
    val center = anchor ?: return
    val t = Math.toRadians(tiltDeg.toDouble())
    val worldUp = Vector3(0f, 1f, 0f)
    val f = anchorForward
    val dir = (f * cos(t).toFloat() + worldUp * sin(t).toFloat()).normalize()
    val up = (worldUp * cos(t).toFloat() - f * sin(t).toFloat()).normalize()
    val rot = Quaternion.lookRotation(dir, up)

    if (projection == Projection.Flat) {
      // 读界面上的值不读设置：摇杆缩放时只改了内存里的值
      val distance = ui.screenDistance.value
      val width = ui.screenWidth.value
      val seg = request?.segments?.getOrNull(segmentIndex)
      val height = width / (seg?.let { aspectOf(it) } ?: (16f / 9f))
      videoEntity?.setComponent(Transform(Pose(center + dir * distance, rot)))
      videoEntity?.setComponent(Scale(Vector3(width / PlayerPrefs.DEFAULT_WIDTH)))
      // 字幕贴在屏幕下部、略靠前；跟着距离缩放，看起来大小不变
      val d = distance - 0.05f
      overlayEntity?.setComponent(Transform(Pose(center + dir * d - up * (height * 0.36f), rot)))
      overlayEntity?.setComponent(Scale(Vector3(d / OVERLAY_DISTANCE)))
    } else {
      // 球面以头为中心；放大缩小时沿视线方向前后挪（见 PlayerPrefs.vrZoom）
      val radius = if (projection.is360) SPHERE_RADIUS else DOME_RADIUS
      videoEntity?.setComponent(Transform(Pose(center + dir * (ui.vrZoom.value * radius), rot)))
      overlayEntity?.setComponent(
          Transform(Pose(center + dir * OVERLAY_DISTANCE - up * 0.42f, rot)))
      overlayEntity?.setComponent(Scale(Vector3(1f)))
    }
    if (controlsVisible) placeControls(center, dir, up)
  }

  private fun loadSegment(index: Int, startMs: Long) {
    val req = request ?: return
    val seg = req.segments[index]
    segmentIndex = index
    ui.segmentIndex.value = index
    ui.segment.value = if (req.segments.size > 1) "第 ${index + 1} / ${req.segments.size} 段" else ""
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
      showControls()
    }
  }

  /** 每半秒刷新时间、看要不要藏面板；每 10 秒报一次进度（和客户端 PlaybackSession 一样的间隔）。 */
  private fun startTicking() {
    tickJob?.cancel()
    val clockFormat = SimpleDateFormat("HH:mm", Locale.getDefault())
    val battery = getSystemService(BATTERY_SERVICE) as BatteryManager
    tickJob =
        scope.launch {
          var n = 0
          while (isActive) {
            if (pendingSeek == null) ui.positionMs.value = player.currentPosition
            ui.durationMs.value = player.duration.coerceAtLeast(0)
            if (++n % 20 == 0) {
              if (player.isPlaying) reporter?.progress(player.currentPosition, paused = false)
              ui.clock.value = clockFormat.format(Date())
              ui.battery.value = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
              // 头显侧面的音量键改了音量，面板上的竖条跟着变
              refreshVolume()
            }
            // 播放中 5 秒没碰面板就藏起来（4XVR、Skybox 都这样）；暂停、开着子面板时不藏
            if (controlsVisible && player.isPlaying && ui.sub.value == SubPanel.None &&
                SystemClock.uptimeMillis() - lastActivity > HIDE_AFTER_MS) {
              hideControls()
            }
            delay(500)
          }
        }
    ui.clock.value = clockFormat.format(Date())
    ui.battery.value = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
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
    private const val BAR_PANEL = 1
    private const val OVERLAY_PANEL = 2
    private const val BUTTONS_PANEL = 3
    private const val CARD_PANEL = 4
    private const val OVERLAY_WIDTH = 1.6f

    /**
     * 控制面板每米多少 dp、离眼睛多远、往下多少度。照 Skybox 截图量的：控制条大约占视野宽度的一半弱（约 42°），
     * 720dp 宽的控制条在 1.1 米处约 0.85 米宽。
     */
    private const val PANEL_DP_PER_METER = 850f
    private const val CONTROLS_DISTANCE = 1.1f
    private const val CONTROLS_DROP_DEG = 12f

    /** 球面片的字幕放在多远（米）：太近看着累，太远字小。平面片贴在屏幕上，按这个距离折算缩放。 */
    private const val OVERLAY_DISTANCE = 2.0f
    private const val HIDE_AFTER_MS = 5_000L
    private const val DOME_RADIUS = 50f

    /** 无级缩放的速度：平面屏幕按住一秒变大约 1.5 倍；VR 片按住一秒挪球半径的 30%（整个范围约 3 秒）。 */
    private const val FLAT_ZOOM_PER_SECOND = 0.405f // ln(1.5)
    private const val VR_ZOOM_PER_SECOND = 0.3f
    private const val SPHERE_RADIUS = 300f
    private const val EMBYJAV_PACKAGE = "com.localemby.localemby"
  }
}
