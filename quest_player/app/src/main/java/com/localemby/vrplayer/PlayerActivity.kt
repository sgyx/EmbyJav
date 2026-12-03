package com.localemby.vrplayer

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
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
import com.meta.spatial.core.Vector4
import com.meta.spatial.runtime.LayerFilters
import com.meta.spatial.runtime.PanelSceneObject
import com.meta.spatial.runtime.ReferenceSpace
import com.meta.spatial.runtime.SessionState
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
import com.meta.spatial.toolkit.SceneObjectSystem
import com.meta.spatial.toolkit.Transform
import com.meta.spatial.toolkit.UIPanelSettings
import com.meta.spatial.toolkit.VideoSurfacePanelRegistration
import com.meta.spatial.toolkit.Visible
import com.meta.spatial.vr.LocomotionSystem
import com.meta.spatial.vr.VRFeature
import com.localemby.vrplayer.library.LIBRARY_HEIGHT_DP
import com.localemby.vrplayer.library.LIBRARY_WIDTH_DP
import com.localemby.vrplayer.library.LibraryController
import com.localemby.vrplayer.library.LibraryPanel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.exp
import kotlin.math.roundToInt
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
  private var recenterJob: Job? = null

  /** 摇杆快进还没真的跳过去的目标位置（ms）；有它时进度条显示它，不显示播放器的位置。 */
  private var pendingSeek: Long? = null

  /** 这一串快进从哪开始、什么时候开始按的、上一下的时间和方向（按得越久步子越大）。 */
  private var seekOrigin = 0L
  private var seekHoldStart = 0L
  private var lastSeekAt = 0L
  private var lastSeekSign = 0

  /** 画面固定在重置那一刻的位姿；手动调倾角时，以那一刻的画面上沿为基准。 */
  private var anchor: Pose? = null
  private var anchorTiltDeg = 0f
  private var tiltDeg = 0f

  private var controlsVisible = true

  /**
   * 头显里的片库（docs/client/quest_vr_app.md 第 4 节）。从 Quest 主页打开时一进来就是它；播放中按 X 叫出来，视频暂停变暗。
   * lazy：要等 Activity 有了 Context 才能建。
   */
  private val library by lazy {
    LibraryController(this, scope) { req ->
      fromEmbyJav = false
      startRequest(req)
    }
  }
  private var libraryEntity: Entity? = null
  private var libraryHasRenderPosition = false
  private var libraryPlacementJob: Job? = null
  private var controlsPlacementJob: Job? = null

  /** 片库开着：帧循环里的手柄读它，摇杆和握持让给面板。 */
  @Volatile private var libraryVisible = false

  /** 开片库时暂停的：关片库接着播。 */
  private var pausedByLibrary = false

  /** 这部片是 2D 的 EmbyJav 交过来的：关闭时回 EmbyJav；从片库选的关闭时回片库。 */
  private var fromEmbyJav = false
  private var lastActivity = 0L

  /** 面板藏着时按一次 B 提示、两秒内再按才退出，免得误按就退出。 */
  private var backArmedUntil = 0L

  /** 用户在这部片里把字幕关了：换段时不再自动打开。 */
  private var subtitlesOff = false
  private var subtitlePicked = false

  override fun registerFeatures(): List<SpatialFeature> = listOf(VRFeature(this), ComposeFeature())

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    VrLog.init(this)
    prefs = PlayerPrefs(this)
    audio = getSystemService(AUDIO_SERVICE) as AudioManager
    ui.screenDistance.value = prefs.screenDistance
    ui.screenWidth.value = prefs.screenWidth
    ui.vrZoom.value = prefs.vrZoom
    ui.subtitleSize.value = prefs.subtitleSize
    ui.screenHeight.value = prefs.screenHeight
    ui.brightness.value = prefs.brightness
    ui.contrast.value = prefs.contrast
    ui.sharpen.value = prefs.sharpen
    refreshVolume()
    val bufferBytes = bufferBytes()
    // 只记大小，方便实测时对照（docs/client/quest_vr_app.md 第 2.3 节）
    VrLog.i("堆上限 ${Runtime.getRuntime().maxMemory() / MB} MB，缓冲上限 ${bufferBytes / MB} MB")
    player =
        ExoPlayer.Builder(this)
            // 跳转后攒 0.5 秒就开播（默认 2.5 秒，用户觉得摇杆快进后「顿一下」，Skybox 是无缝接上的）。
            // 时长上限之外一定要设字节上限：不设时默认约 144 MB，100 Mbps 的片只够 11 秒左右，
            // 15–40 秒的时长设置根本到不了（看 media3 1.4.1 的 DefaultLoadControl 源码确认的）。
            // 字节上限优先（prioritizeTime = false）：1.4.1 里按时间优先不看堆余量，可能撑爆内存
            .setLoadControl(
                DefaultLoadControl.Builder()
                    .setBufferDurationsMs(20_000, 40_000, 500, 1_000)
                    .setTargetBufferBytes(bufferBytes)
                    .setPrioritizeTimeOverSizeThresholds(false)
                    .build())
            .build()
    // 跳到最近的关键帧，不解码到精确位置：快进快退 10 秒差一两秒没关系，换来跳转快得多
    player.setSeekParameters(SeekParameters.CLOSEST_SYNC)
    player.addListener(
        object : Player.Listener {
          // 播放按钮跟「要不要播」走，不跟「正在出画面」走：跳转缓冲时 isPlaying 会短暂变 false，按钮就闪成播放
          // 暂停 / 继续也按「要不要播」报：按 isPlaying 报的话，每次跳转缓冲都会多报一对 pause、unpause，
          // 快进一下连发 3 次 Progress（10-30 实测日志）
          override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            ui.playing.value = playWhenReady
            reporter?.progress(player.currentPosition, paused = !playWhenReady,
                event = if (playWhenReady) "unpause" else "pause")
          }

          override fun onIsPlayingChanged(isPlaying: Boolean) {
            touch()
          }

          override fun onPlaybackStateChanged(state: Int) {
            if (state == Player.STATE_ENDED) onSegmentEnded()
          }

          override fun onPlayerError(error: PlaybackException) {
            ui.message.value = "播放出错：${error.errorCodeName}"
            VrLog.w("播放出错", error)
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
            onTrigger = { hit -> main.post { onTrigger(hit) } },
            libraryOpen = { libraryVisible },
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
          VrLog.w("读不懂交过来的参数：${e.javaClass.simpleName}")
          null
        }
    // 从 Quest 主页直接打开（没带片）：进片库（onSceneReady 里打开）
    if (req == null || req.segments.isEmpty()) return
    fromEmbyJav = true
    startRequest(req)
  }

  /** 开始播一部（EmbyJav 交过来的，或片库里选的）：先给正在播的报 Stopped，再换成新的。 */
  private fun startRequest(req: PlayRequest) {
    if (request != null) library.markStale()
    reporter?.stop(player.currentPosition)
    request = req
    reporter = EmbyReporter(req)
    stoppedInBackground = false
    pausedBySystem = false
    heldByUnmount = false
    // 这部片以前在这里换过投影，就用换过的（标签判断不准的片不用每次再换）
    projection = prefs.projectionOf(req.title) ?: req.projection
    ui.mono.value = prefs.monoOf(req.title)
    subtitlesOff = false
    player.setPlaybackSpeed(1f)
    ui.speed.value = 1f
    ui.title.value = req.title
    ui.message.value = ""
    ui.segments.value =
        if (req.segments.size > 1) List(req.segments.size) { "第 ${it + 1} 段" } else listOf(req.title)
    library.ui.playingTitle.value = req.title
    if (sceneReady) {
      hideLibrary(resume = false)
      showVideo()
      loadSegment(req.startIndex.coerceIn(0, req.segments.lastIndex), req.startTicks / 10_000)
      controlsVisible = false
      showControls()
      requestRecenter("开始播放")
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
      VrLog.i("已去掉摇杆移动")
    } catch (e: Exception) {
      VrLog.w("去不掉摇杆移动：${e.javaClass.simpleName}")
    }
    barEntity = Entity.create(Panel(BAR_PANEL), Transform(), Visible(true))
    buttonsEntity = Entity.create(Panel(BUTTONS_PANEL), Transform(), Visible(true))
    cardEntity = Entity.create(Panel(CARD_PANEL), Transform(), Visible(false))
    // 字幕层不接射线，不然点画面时会点到它
    overlayEntity = Entity.create(Panel(OVERLAY_PANEL), Transform(), Visible(true), Scale(Vector3(1f)),
        Hittable(MeshCollision.NoCollision))
    // 片库面板：握持键能抓着挪（Grabbable，FACE = 抓着的时候面板转向人；平时 SDK 不动它，反编译 0.14.0 看过）。
    // 躺着抓着挪时转得对不对没试过（docs/QA_PENDING.md 2026-11-17）
    libraryEntity =
        Entity.create(Panel(LIBRARY_PANEL), Transform(), Visible(false), Grabbable(true, GrabbableType.FACE))
    sceneReady = true
    val req = request
    if (req != null) {
      showVideo()
      loadSegment(req.startIndex.coerceIn(0, req.segments.lastIndex), req.startTicks / 10_000)
    } else {
      // 从 Quest 主页打开：直接进片库（用户 2026-10-30 定），控制条先藏着
      hideControls()
      libraryVisible = true
    }
    library.start()
    requestRecenter("打开应用")
    startTicking()
  }

  override fun registerPanels(): List<PanelRegistration> =
      listOf(
          uiPanel(BAR_PANEL, BAR_WIDTH_DP, BAR_HEIGHT_DP) { ControlBar(ui, controls) },
          uiPanel(BUTTONS_PANEL, BUTTONS_WIDTH_DP, BUTTONS_HEIGHT_DP) { RoundButtons(ui, controls) },
          uiPanel(CARD_PANEL, CARD_WIDTH_DP, CARD_HEIGHT_DP) { PopupCard(ui, controls) },
          ComposeViewPanelRegistration(
              LIBRARY_PANEL,
              composeViewCreator = { _, ctx -> ComposeView(ctx).apply { setContent { LibraryPanel(library) } } },
              settingsCreator = {
                UIPanelSettings(
                    shape =
                        QuadShapeOptions(
                            width = LIBRARY_WIDTH_DP / LIBRARY_DP_PER_METER,
                            height = LIBRARY_HEIGHT_DP / LIBRARY_DP_PER_METER),
                    // 贴图像素 = dp × 288 × 缩放 / 160：1280 dp 按 1.0 是 2304 像素，超过官方建议的单块上限 2064，
                    // 按 0.85 是 1958（文字仍比头显像素密，看得清）
                    display = DpPerMeterDisplayOptions(dpPerMeter = LIBRARY_DP_PER_METER, resolutionScale = 0.85f),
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
          reporter?.progress(player.currentPosition, paused = !player.playWhenReady)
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
          VrLog.i("屏幕宽 $meters")
          layout()
        }

        override fun setTilt(degrees: Float) {
          touch()
          tiltDeg = degrees
          ui.tilt.value = degrees
          layout()
        }

        override fun setScreenHeight(meters: Float) {
          touch()
          prefs.screenHeight = meters
          ui.screenHeight.value = meters
          layout()
        }

        override fun setMono(on: Boolean) {
          touch()
          ui.mono.value = on
          request?.let { prefs.saveMono(it.title, on) }
          // 立体模式在注册画面时定，换了要重建（和换投影一样）
          showVideo()
        }

        override fun setBrightness(v: Float) {
          touch()
          prefs.brightness = v
          ui.brightness.value = v
          applyPicture()
        }

        override fun setContrast(v: Float) {
          touch()
          prefs.contrast = v
          ui.contrast.value = v
          applyPicture()
        }

        override fun setSharpen(on: Boolean) {
          touch()
          prefs.sharpen = on
          ui.sharpen.value = on
          applyPicture()
        }

        override fun setVrZoom(zoom: Float) {
          touch()
          prefs.vrZoom = zoom.coerceIn(VR_ZOOM_MIN, VR_ZOOM_MAX)
          ui.vrZoom.value = prefs.vrZoom
          VrLog.i("VR 缩放 ${prefs.vrZoom}")
          layout()
        }

        override fun resetView() {
          touch()
          requestRecenter("重置视角", byUser = true, showHint = true)
        }

        override fun resetScreen() {
          setScreenDistance(PlayerPrefs.DEFAULT_DISTANCE)
          setScreenWidth(PlayerPrefs.DEFAULT_WIDTH)
          setScreenHeight(0f)
          setVrZoom(0f)
          requestRecenter("恢复默认", byUser = true)
        }

        override fun openSub(p: SubPanel) {
          touch()
          ui.sub.value = if (ui.sub.value == p) SubPanel.None else p
          placeCard()
        }

        // 关闭：EmbyJav 交过来的回 EmbyJav（和以前一样），片库里选的回片库
        override fun exit() = if (fromEmbyJav) exitToEmbyJav() else closePlayback()

        override fun openLibrary() = showLibrary()

        override fun onPress() {
          touch()
        }
      }

  // ── 系统事件：系统菜单、摘头显、退到后台、长按 Meta 键 ──────────────
  // 2026-10-30 以前一个都没接：开系统菜单、摘下头显时视频接着播，进度也接着报（docs/client/quest_vr_app.md 第 3.1 节）。
  // 做法照官方 MediaPlayerSample（onSessionStateChanged）和 PremiumMediaSample（摘头显、onVRPause、onRecenter）。

  /** 被系统菜单 / 弹窗暂停前是不是在播：菜单关掉后只在这种情况下接着播。 */
  private var pausedBySystem = false

  /** 摘下头显时暂停的：戴回来不自动接着播（人可能已经走开或睡着了），亮出面板等用户按。 */
  private var heldByUnmount = false

  /** 退到后台时报过 Stopped（Emby 据此存下位置），回来要重新报 Playing。 */
  private var stoppedInBackground = false

  private var placementNeedsRefocus = false
  private var anchorHasRenderPosition = false
  private var anchorPositionTracked = false

  override fun onSessionStateChanged(state: SessionState) {
    super.onSessionStateChanged(state)
    VrLog.i("会话状态 $state")
    main.post {
      when (state) {
        // 按 Meta 键开系统菜单、「追踪丢失」这类系统弹窗：应用还看得见但收不到手柄，视频不该自己往下播
        SessionState.VISIBLE -> {
          if (player.playWhenReady) {
            pausedBySystem = true
            player.pause()
          }
        }
        SessionState.FOCUSED -> {
          if (pausedBySystem && !heldByUnmount) player.play()
          pausedBySystem = false
          // 「关闭追踪并继续」会停止并恢复会话，旧会话里摆的片库可能已不在新视图中央。
          if (placementNeedsRefocus && sceneReady) {
            if (libraryVisible) placeLibrary("追踪会话恢复")
            if (request != null) restorePlaybackPosition()
          }
          placementNeedsRefocus = false
        }
        SessionState.STOPPING -> {
          placementNeedsRefocus = true
          recenterJob?.cancel()
          libraryPlacementJob?.cancel()
          controlsPlacementJob?.cancel()
        }
        else -> {}
      }
    }
  }

  override fun onHMDUnmounted() {
    super.onHMDUnmounted()
    VrLog.i("摘下头显")
    main.post {
      heldByUnmount = true
      player.pause()
    }
  }

  override fun onHMDMounted() {
    super.onHMDMounted()
    VrLog.i("戴上头显")
    main.post {
      // 摘着头显冷启动时渲染器可能没有眼位，戴回后补正一次，避免片库留在 SDK 的零高度。
      if (sceneReady) {
        if (libraryVisible && !libraryHasRenderPosition) placeLibrary("戴上头显")
        if (request != null && !anchorHasRenderPosition) restorePlaybackPosition()
      }
      if (!heldByUnmount) return@post
      heldByUnmount = false
      pausedBySystem = false
      if (request != null && !libraryVisible) {
        showControls()
        hint("已暂停，按 A 继续")
      }
    }
  }

  /** 退到后台（回 Quest 主页、切到别的应用）：暂停并报 Stopped，Emby 存下位置；进程在后台被关掉也不丢进度。 */
  override fun onVRPause() {
    super.onVRPause()
    VrLog.i("退到后台")
    main.post {
      if (!::player.isInitialized) return@post
      player.pause()
      if (reporter != null && request != null && !stoppedInBackground) {
        reporter?.stop(player.currentPosition)
        stoppedInBackground = true
      }
    }
  }

  override fun onVRReady() {
    super.onVRReady()
    VrLog.i("回到前台")
    main.post {
      if (!stoppedInBackground) return@post
      stoppedInBackground = false
      val seg = request?.segments?.getOrNull(segmentIndex) ?: return@post
      // 重新开一轮 Playing → Progress → Stopped；暂停着，等用户按播放
      reporter?.start(seg, player.currentPosition)
      reporter?.progress(player.currentPosition, paused = true, event = "pause")
      showControls()
    }
  }

  /** 长按 Meta 键（或系统自己）重置朝向：画面、面板摆回眼前。没追踪（3DoF）时画面会慢慢漂，只能靠它拉回来。 */
  override fun onRecenter(isUserInitiated: Boolean) {
    super.onRecenter(isUserInitiated)
    val reason = if (isUserInitiated) "长按 Meta 键" else "系统重置"
    VrLog.i("系统重置视角（$reason）")
    main.post {
      if (sceneReady) {
        requestRecenter(reason, byUser = isUserInitiated, showHint = isUserInitiated, watchSpaceChange = true)
      }
    }
  }

  // ── 手柄 ────────────────────────────────────────────────────

  private fun onPad(action: PadAction) {
    // 查手柄问题用（「放大闪一下」这类，要知道到底触发了什么），不含令牌和地址
    VrLog.i("手柄 $action")
    if (libraryVisible) {
      when (action) {
        PadAction.Back -> libraryBack()
        PadAction.Library -> toggleLibrary()
        else -> {}
      }
      return
    }
    when (action) {
      PadAction.PlayPause -> {
        controls.togglePlay()
        if (!controlsVisible) hint(if (player.playWhenReady) "继续" else "暂停")
      }
      PadAction.Back -> back()
      PadAction.SeekBack, PadAction.SeekForward -> stickSeek(if (action == PadAction.SeekBack) -1 else 1)
      PadAction.PrevSegment, PadAction.NextSegment -> stepSegment(if (action == PadAction.PrevSegment) -1 else 1)
      PadAction.Library -> toggleLibrary()
    }
  }

  // ── 片库面板 ──────────────────────────────────────────

  private fun toggleLibrary() {
    when {
      !libraryVisible -> showLibrary()
      request != null -> hideLibrary()
      // 没在播片时片库收不起来，以前这里 X 什么都不做，片库摆偏了只能靠长按 Meta 键。
      // 改成重新摆到眼前：换了姿势（坐着打开、躺下再看）按一下 X 就回来
      else -> requestRecenter("按 X", byUser = true)
    }
  }

  /** 叫出片库：视频暂停变暗，片库摆到现在看的方向（躺着、半躺、侧躺都是，见 [placeLibrary]）。 */
  private fun showLibrary() {
    if (request != null && player.playWhenReady) {
      pausedByLibrary = true
      player.pause()
    }
    hideControls()
    libraryVisible = true
    placeLibrary("叫出片库")
    library.onShown()
    applyPicture()
  }

  /** 收起片库；[resume] = 开片库时在播的就接着播。 */
  private fun hideLibrary(resume: Boolean = true) {
    if (!libraryVisible) return
    libraryVisible = false
    libraryPlacementJob?.cancel()
    libraryEntity?.setComponent(Visible(false))
    applyPicture()
    if (resume && pausedByLibrary) player.play()
    pausedByLibrary = false
  }

  /**
   * 优先用渲染帧的双眼中心摆片库。关追踪时 SDK 的观看者和头实体可能共享同一份失准的位置。
   */
  private fun placeLibrary(reason: String) {
    libraryPlacementJob?.cancel()
    libraryPlacementJob = scope.launch {
      val view = awaitViewPose() ?: return@launch
      if (sceneReady && libraryVisible) applyLibraryPose(reason, view)
    }
  }

  private fun applyLibraryPose(reason: String, sample: RenderViewPose.Sample) {
    val view = sample.pose
    val look = view.forward()
    val headUp = view.up()
    val (dir, up) = gazeFrame(look, headUp)
    libraryEntity?.setComponent(Transform(Pose(view.t + dir * LIBRARY_DISTANCE, Quaternion.lookRotation(dir, up))))
    libraryEntity?.setComponent(Visible(true))
    libraryHasRenderPosition = sample.hasPosition
    // 同一次摆放记录双眼视图和 SDK 两路位姿，便于对照录屏判断偏差在朝向还是位置。
    val (pitch, roll) = headAngles(look, headUp)
    VrLog.i("片库摆到眼前（$reason，${sample.source}）：${poseNote(view, pitch, roll)}")
  }

  /** 片库里按 B：先退一层页；已在首页这类根页时，有片在播就收起片库，没有就连按两次退出应用。 */
  private fun libraryBack() {
    if (library.back()) return
    when {
      request != null -> hideLibrary()
      SystemClock.uptimeMillis() < backArmedUntil -> finishApp()
      else -> {
        backArmedUntil = SystemClock.uptimeMillis() + 2000
        hint("再按一次 B 退出")
      }
    }
  }

  /** 关掉正在播的片回到片库（从片库选的片点「关闭」、或在播放中连按两次 B）。 */
  private fun closePlayback() {
    player.pause()
    reporter?.stop(player.currentPosition)
    library.markStale()
    request = null
    reporter = null
    player.stop()
    player.clearMediaItems()
    videoEntity?.destroy()
    videoEntity = null
    ui.title.value = ""
    ui.segment.value = ""
    ui.message.value = ""
    ui.cue.value = ""
    ui.finishAt.value = ""
    library.ui.playingTitle.value = ""
    showLibrary()
  }

  /** 不是 EmbyJav 交过来的：直接退出应用（报 Stopped，等它发出去）。 */
  private fun finishApp() {
    player.pause()
    reporter?.stop(player.currentPosition)
    reporter?.flush()
    finishAndRemoveTask()
  }

  /** 握持 + 摇杆左右换段。没有那一段时只提示，不动。 */
  private fun stepSegment(delta: Int) {
    val req = request ?: return
    val target = segmentIndex + delta
    when {
      req.segments.size <= 1 -> hint("这部只有一段")
      target < 0 -> hint("已经是第一段")
      target > req.segments.lastIndex -> hint("已经是最后一段")
      else -> {
        controls.playSegment(target)
        hint("第 ${target + 1} / ${req.segments.size} 段")
      }
    }
  }

  /**
   * 扳机（4XVR、Skybox 都是扳机管面板显隐）：面板藏着就叫出来；面板开着、射线指着我们的面板，是在点按钮，
   * 交给面板自己处理；指着别处就收起。[hit] 是按下那一刻射线指着的实体。
   */
  private fun onTrigger(hit: Entity?) {
    val onPanel = hit != null && (hit == barEntity || hit == buttonsEntity || hit == cardEntity)
    VrLog.i("手柄 扳机（${if (onPanel) "点在面板上" else if (hit == null) "没指着东西" else "指着别的"}）")
    when {
      // 片库开着：扳机只用来点片库，不叫出 / 收起控制条
      libraryVisible -> {}
      !controlsVisible -> showControls()
      !onPanel -> hideControls()
      else -> touch()
    }
  }

  /**
   * 摇杆快进快退：连推几下、按住连发都先只累加目标，停手 0.25 秒后才真的跳一次。
   * 每推一下就跳一次的话，按住时一秒跳好几次，每次都要重新缓冲，画面一卡一卡的。
   */
  private fun stickSeek(sign: Int) {
    touch()
    val now = SystemClock.uptimeMillis()
    // 连着推、按住连发（两下间隔不到 0.4 秒、方向不变）算同一次：按得越久步子越大（CloudDrive VR 的做法，
    // 用户 2026-10-30 要的）。前 1.5 秒 10 秒一步，到 4 秒 30 秒一步，再往后 60 秒一步
    if (pendingSeek == null || now - lastSeekAt > 400 || sign != lastSeekSign) {
      seekHoldStart = now
      seekOrigin = pendingSeek ?: player.currentPosition
    }
    lastSeekAt = now
    lastSeekSign = sign
    val held = now - seekHoldStart
    val step = if (held < 1_500) 10_000L else if (held < 4_000) 30_000L else 60_000L
    val dur = player.duration.coerceAtLeast(0)
    val target = ((pendingSeek ?: player.currentPosition) + sign * step).coerceIn(0, dur)
    pendingSeek = target
    ui.positionMs.value = target
    // 画面中间浮出「快进 +1:30 → 00:12:34」：面板开着也显示，知道一共跳了多少
    val delta = (target - seekOrigin) / 1000
    val sign2 = if (delta < 0) "-" else "+"
    val abs = kotlin.math.abs(delta)
    hint("${if (sign < 0) "快退" else "快进"} $sign2${abs / 60}:%02d → ${clock(target)}".format(abs % 60))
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
    VrLog.i("缩放结束：屏幕宽 ${prefs.screenWidth}，VR 缩放 ${prefs.vrZoom}")
  }

  /** B / Y：先收子面板，再收面板，面板藏着时按两次退出。 */
  private fun back() {
    when {
      ui.sub.value != SubPanel.None -> {
        ui.sub.value = SubPanel.None
        touch()
      }
      controlsVisible -> hideControls()
      SystemClock.uptimeMillis() < backArmedUntil -> if (fromEmbyJav) exitToEmbyJav() else closePlayback()
      else -> {
        backArmedUntil = SystemClock.uptimeMillis() + 2000
        hint(if (fromEmbyJav) "再按一次 B 回 EmbyJav" else "再按一次 B 回片库")
      }
    }
  }

  /** 握持键拖动：画面（连同字幕、面板）绕头转，手柄转多少画面转多少。 */
  private fun dragView(yawDeg: Float, pitchDeg: Float) {
    val pose = anchor ?: return
    touch()
    anchor = Pose(pose.t, (Quaternion(0f, yawDeg, 0f) * pose.q).normalize())
    tiltDeg = (tiltDeg + pitchDeg).coerceIn(TILT_MIN, TILT_MAX)
    ui.tilt.value = tiltDeg
    layout()
  }

  // ── 控制面板显示 / 隐藏 ──────────────────────────────────────────

  private fun touch() {
    lastActivity = SystemClock.uptimeMillis()
  }

  /**
   * 叫出面板：摆到头现在朝的方向（转过头后不用回头找面板），抬头多少就抬多少、侧躺时跟着头转，和片库一个摆法
   * （[gazeFrame]）。以前抬头不到 25° 当平视，半躺时控制条落在视线下面一大截；用户 2026-11-17 说要像 Skybox
   * 那样「整个界面到面前」。
   */
  private fun showControls() {
    touch()
    if (controlsVisible) return
    controlsVisible = true
    controlsPlacementJob?.cancel()
    controlsPlacementJob = scope.launch {
      val sample = awaitViewPose() ?: return@launch
      if (!sceneReady || !controlsVisible) return@launch
      val head = sample.pose
      // 往下多少度由 placeControls 加，这里不重复
      val (dir, up) = gazeFrame(head.forward(), head.up())
      placeControls(head.t, dir, up)
      val (pitch, roll) = headAngles(dir, up)
      VrLog.i("叫出控制条（${sample.source}）：${poseNote(head, pitch, roll)}")
    }
    barEntity?.setComponent(Visible(true))
    buttonsEntity?.setComponent(Visible(true))
    placeCard()
  }

  private fun hideControls() {
    controlsVisible = false
    controlsPlacementJob?.cancel()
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
    val (toBar, barUpVec) = tiltFrame(dir, -CONTROLS_DROP_DEG, up)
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
    // 单眼：两只眼都看左（上）半边，3D 片当 2D 看（Skybox、4XVR 都有；看着累或者片子左右眼对不齐时用）
    val mono = ui.mono.value
    val stereo =
        when (projection) {
          Projection.Dome180Sbs, Projection.Sphere360Sbs -> if (mono) StereoMode.MonoLeft else StereoMode.LeftRight
          Projection.Dome180Tb, Projection.Sphere360Tb -> if (mono) StereoMode.MonoUp else StereoMode.UpDown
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
    layout()
    // 画面层建好要一点时间：现在试一次，一秒后再补一次
    applyPicture()
    main.postDelayed({ applyPicture() }, 1_000)
  }

  /**
   * 亮度、对比度、锐化：直接改画面那一层合成层的颜色缩放 / 偏移和滤镜，不用重建画面、不耗解码。
   * 对比度绕 0.5 灰缩放（out = (in - 0.5) × 对比度 + 0.5 + 亮度）。SDK 只给了接口没写文档，效果待 Quest 实测。
   */
  private fun applyPicture() {
    val entity = videoEntity ?: return
    // 开着片库时画面压暗到三成，片库看得清、也知道片还在后面
    val dim = if (libraryVisible) 0.3f else 1f
    val scale = ui.contrast.value * dim
    val bias = (0.5f * (1f - ui.contrast.value) + ui.brightness.value) * dim
    val filters = if (ui.sharpen.value) LayerFilters.NORMAL_SHARPENING else 0
    try {
      systemManager.findSystem<SceneObjectSystem>().getSceneObject(entity)?.thenAccept { obj ->
        main.post {
          try {
            val layer = (obj as? PanelSceneObject)?.layer ?: return@post
            layer.setColorScaleBias(Vector4(scale, scale, scale, 1f), Vector4(bias, bias, bias, 0f))
            layer.setFilters(filters)
          } catch (e: Exception) {
            VrLog.w("调画面失败：${e.javaClass.simpleName}")
          }
        }
      }
    } catch (e: Exception) {
      VrLog.w("找不到画面层：${e.javaClass.simpleName}")
    }
  }

  private fun aspectOf(seg: PlayRequest.Segment): Float =
      if (seg.width > 0 && seg.height > 0) seg.width.toFloat() / seg.height else 16f / 9f

  /** 追踪恢复时重新取眼位。正在观看的角度和用户调过的屏幕高度仍沿用当前布局。 */
  private fun restorePlaybackPosition() {
    recenterJob?.cancel()
    recenterJob = scope.launch {
      val sample = awaitViewPose() ?: return@launch
      if (!sceneReady || request == null) return@launch
      val previous = anchor
      if (previous == null) {
        recenter(sample, "追踪会话恢复", byUser = false)
      } else if (sample.hasPosition && (!sample.positionTracked || !anchorPositionTracked)) {
        anchor = Pose(sample.pose.t, previous.q)
        anchorHasRenderPosition = true
        anchorPositionTracked = sample.positionTracked
        controlsPlacementJob?.cancel()
        layout()
        VrLog.i("播放眼位恢复（${sample.source}）：${sample.pose.t}")
      }
    }
  }

  /**
   * 重置视角：先按现在读到的位姿摆一次；[watchSpaceChange] 时再盯 [SPACE_CHANGE_WATCH_MS]，位姿突变（[poseJumped]）
   * 就按突变后的位姿再摆。
   *
   * 为什么要盯：长按 Meta 键时 `onRecenter` 先到，系统换坐标系可能晚几帧。用户 2026-11-19、11-27 两次关灯平躺重置都
   * 「偏下」，中间改过算法、改过位姿来源都没好，而照读到的视线摆、读到的又和人眼一致的话不可能偏，剩下最可能的就是
   * 读到的是旧坐标系的头（推断，见 docs/QA_PENDING.md）。11-19 的版本固定在 0.15 / 0.6 / 1.5 秒各摆一次，转头后
   * 会把界面挪走；这里只认突变，人自己转头不会触发。盯的过程中每 250 ms 记一行姿势，下次偏了能看出来到底跳没跳。
   */
  private fun requestRecenter(
      reason: String,
      byUser: Boolean = false,
      showHint: Boolean = false,
      watchSpaceChange: Boolean = false,
  ) {
    recenterJob?.cancel()
    recenterJob = scope.launch {
      val current = awaitViewPose()
      if (current == null) {
        VrLog.w("重置视角失败（$reason）：读不到头部位姿")
        if (showHint) hint("暂时读不到视角，请重试")
        return@launch
      }
      recenter(current, reason, byUser)
      if (showHint) resetHint(current.pose)
      if (!watchSpaceChange) return@launch

      val start = SystemClock.uptimeMillis()
      var last: RenderViewPose.Sample = current
      var lastAt = start
      var nextTrace = 0L
      var jumps = 0
      var usedRenderPosition = current.hasPosition
      while (SystemClock.uptimeMillis() - start < SPACE_CHANGE_WATCH_MS) {
        delay(16)
        val now = SystemClock.uptimeMillis()
        val sample = readViewPose() ?: continue
        // 已有有效眼位时，短暂掉帧不应让再次摆放回退到 SDK 的零高度。
        if (usedRenderPosition && !sample.hasPosition) continue
        val p = sample.pose
        val t = now - start
        if (!usedRenderPosition && sample.hasPosition) {
          usedRenderPosition = true
          recenter(sample, "$reason·眼位就绪", byUser)
          if (showHint) resetHint(p)
        }
        // SDK 与渲染眼位的来源变化不算参考空间突变。
        if (last.hasPosition == sample.hasPosition && poseJumped(last.pose, p, now - lastAt)) {
          jumps++
          // 换坐标系可能要两三帧才稳：等一帧再取
          delay(32)
          val settled = awaitViewPose()?.takeIf { it.hasPosition || !usedRenderPosition } ?: sample
          usedRenderPosition = settled.hasPosition
          VrLog.i("重置后 ${t}ms 位姿突变（第 $jumps 次），按新位姿再摆")
          recenter(settled, "$reason·坐标系换过后", byUser)
          if (showHint) resetHint(settled.pose)
          last = settled
          lastAt = SystemClock.uptimeMillis()
          continue
        }
        if (t >= nextTrace) {
          val (pp, rr) = headAngles(p.forward(), p.up())
          VrLog.i("重置后 ${t}ms：抬头 ${pp.roundToInt()}° 歪头 ${rr.roundToInt()}° (%.2f, %.2f, %.2f)".format(p.t.x, p.t.y, p.t.z))
          nextTrace = t + 250
        }
        last = sample
        lastAt = now
      }
      VrLog.i("重置（$reason）盯完 ${SPACE_CHANGE_WATCH_MS}ms，位姿突变 $jumps 次")
    }
  }

  /** 重置后提示里带上读到的抬头角度：关灯躺着时用户看一眼就能告诉我们读数和实际姿势对不对得上（平躺应接近 90°）。 */
  private fun resetHint(head: Pose) {
    val (pitch, _) = headAngles(head.forward(), head.up())
    hint("视角已重置 · 抬头 ${pitch.roundToInt()}°")
  }

  private fun recenter(sample: RenderViewPose.Sample, reason: String, byUser: Boolean) {
    val head = sample.pose
    val look = head.forward()
    val headUp = head.up()
    val (pitch, roll) = headAngles(look, headUp)
    val (dir, up) = if (byUser) {
      // 显式重置以视线为准，倾角旋钮仍可在重置后微调。平面屏原先的高度偏移只在本次使用中归零。
      tiltDeg = pitch.coerceIn(TILT_MIN, TILT_MAX)
      if (projection == Projection.Flat) ui.screenHeight.value = 0f
      gazeFrame(look, headUp)
    } else {
      val (forward, tilt) = pictureGaze(look, headUp, LYING_PITCH_DEG, Vector3(0f, 0f, -1f))
      tiltDeg = tilt
      tiltFrame(forward, tilt)
    }
    anchorTiltDeg = tiltDeg
    anchor = Pose(head.t, Quaternion.lookRotation(dir, up))
    anchorHasRenderPosition = sample.hasPosition
    anchorPositionTracked = sample.positionTracked
    ui.tilt.value = tiltDeg
    VrLog.i("摆正（$reason，${sample.source}）：倾角 ${tiltDeg.roundToInt()}°；${poseNote(head, pitch, roll)}")
    controlsPlacementJob?.cancel()
    layout()
    if (libraryVisible) {
      libraryPlacementJob?.cancel()
      applyLibraryPose(reason, sample)
    }
  }

  /** 日志里记头的姿势和位置：没追踪时头的位置、朝向给的是什么，只有在头显里跑了才知道（不含任何账号、地址）。 */
  private fun poseNote(head: Pose, pitch: Float, roll: Float): String {
    val base = "抬头 ${pitch.roundToInt()}°，歪头 ${roll.roundToInt()}°，头在 (%.2f, %.2f, %.2f)".format(head.t.x, head.t.y, head.t.z)
    // 另一个来源（头实体 / 观看者位姿）读到的，对照用：差得多就说明关追踪时两者不是一回事
    val viewer = viewerPose()
    val entity = localHeadPose()
    fun brief(name: String, p: Pose?): String {
      if (p == null || !p.isUsableHeadPose()) return "$name 读不到"
      val (pp, rr) = headAngles(p.forward(), p.up())
      return "$name 抬头 ${pp.roundToInt()}° 歪头 ${rr.roundToInt()}° (%.2f, %.2f, %.2f)".format(p.t.x, p.t.y, p.t.z)
    }
    return "$base｜${brief("观看者", viewer)}｜${brief("头实体", entity)}"
  }

  /** 按基准、上下角度、平面屏幕的距离和大小，摆画面、字幕层、控制面板。 */
  private fun layout() {
    val pose = anchor ?: return
    val center = pose.t
    val (dir, up) = tiltFrame(pose.forward(), tiltDeg - anchorTiltDeg, pose.up())
    val rot = Quaternion.lookRotation(dir, up)

    if (projection == Projection.Flat) {
      // 读界面上的值不读设置：摇杆缩放时只改了内存里的值
      val distance = ui.screenDistance.value
      val width = ui.screenWidth.value
      val seg = request?.segments?.getOrNull(segmentIndex)
      val height = width / (seg?.let { aspectOf(it) } ?: (16f / 9f))
      // 上下平移：沿画面自己的「上」挪，倾斜过的屏幕也是顺着屏幕面挪
      val lift = up * ui.screenHeight.value
      videoEntity?.setComponent(Transform(Pose(center + dir * distance + lift, rot)))
      videoEntity?.setComponent(Scale(Vector3(width / PlayerPrefs.DEFAULT_WIDTH)))
      // 字幕贴在屏幕下部、略靠前；跟着距离缩放，看起来大小不变
      val d = distance - 0.05f
      overlayEntity?.setComponent(Transform(Pose(center + dir * d + lift - up * (height * 0.36f), rot)))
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
    library.markStale()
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
            ui.finishAt.value = finishAt(clockFormat)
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

  /** 会话刚恢复时，SDK 可能已给出位姿，OpenXR 却还未交出有效眼位。先等几帧再决定是否回退。 */
  private suspend fun awaitViewPose(): RenderViewPose.Sample? {
    val start = SystemClock.uptimeMillis()
    var sample = readViewPose()
    while (sample?.hasPosition != true && SystemClock.uptimeMillis() - start < VIEW_POSE_WAIT_MS) {
      delay(16)
      sample = readViewPose() ?: sample
    }
    return sample
  }

  /** 片库、播放画面与控制条都在 OpenXR 双眼中心摆放。SDK 头位姿是双眼数据暂不可用时的回退。 */
  private fun readViewPose(): RenderViewPose.Sample? {
    val render = RenderViewPose.read(scene)
    if (render?.hasPosition == true) return render
    val viewer = viewerPose()?.takeIf { it.isUsableHeadPose() }
    val sdk = if (viewer == null || viewer.isNeutralHeadPose()) {
      localHeadPose()?.takeIf { it.isUsableHeadPose() } ?: viewer
    } else {
      viewer
    }
    if (sdk == null) return render
    return if (render == null) RenderViewPose.Sample(sdk) else render.copy(pose = Pose(sdk.t, render.pose.q))
  }

  private fun viewerPose(): Pose? =
      try {
        scene.getViewerPose()
      } catch (e: Exception) {
        null
      }

  /** 照现在的速度看完整部（这一段剩下的 + 后面各段）是几点；时长还不知道时返回空。 */
  private fun finishAt(format: SimpleDateFormat): String {
    val req = request ?: return ""
    val dur = player.duration
    if (dur <= 0) return ""
    val later = req.segments.drop(segmentIndex + 1).sumOf { it.runTimeTicks / 10_000 }
    val remaining = ((dur - player.currentPosition).coerceAtLeast(0) + later) / player.playbackParameters.speed
    return format.format(Date(System.currentTimeMillis() + remaining.toLong()))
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
    sceneReady = false
    recenterJob?.cancel()
    libraryPlacementJob?.cancel()
    controlsPlacementJob?.cancel()
    // 用户直接从系统菜单关掉时也要报 Stopped，不然 Emby 一直显示「正在播放」
    reporter?.stop(player.currentPosition)
    reporter?.flush()
    tickJob?.cancel()
    player.release()
    super.onSpatialShutdown()
  }

  companion object {
    private const val BAR_PANEL = 1
    private const val OVERLAY_PANEL = 2
    private const val BUTTONS_PANEL = 3
    private const val CARD_PANEL = 4
    private const val LIBRARY_PANEL = 5

    /** 片库面板：每米 600 dp（比控制条的 850 稀，字更大），1.8 米外，约占视野 60°。 */
    private const val LIBRARY_DP_PER_METER = 600f
    private const val LIBRARY_DISTANCE = 1.8f
    private const val VIEW_POSE_WAIT_MS = 400L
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

    /** 自动摆画面时（打开应用、开始播）：抬头 / 低头超过多少度才照视线摆。第一版播放器用过同样的 25°。 */
    private const val LYING_PITCH_DEG = 25f
    /** 长按 Meta 键后盯位姿突变多久（[requestRecenter]）。系统换坐标系一般在几帧内，2 秒留足余量。 */
    private const val SPACE_CHANGE_WATCH_MS = 2_000L

    private const val MB = 1024L * 1024

    /**
     * 缓冲字节上限：256 MB（100 Mbps 约 20 秒），但不超过堆的一半，免得 Quest 给的堆比预想的小时撑爆内存。
     * 数值是起点，要在 Quest 上实测（docs/client/quest_vr_app.md 第 2.3 节）。
     */
    private fun bufferBytes(): Int =
        minOf(256 * MB, Runtime.getRuntime().maxMemory() / 2).toInt()
  }
}

/** 本机头的位姿（还没有第一帧时是原点）。 */
private fun localHeadPose(): Pose? =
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
