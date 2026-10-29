package com.localemby.vrplayer

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.util.Log
import androidx.compose.ui.platform.ComposeView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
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
import com.meta.spatial.toolkit.MediaPanelRenderOptions
import com.meta.spatial.toolkit.MediaPanelSettings
import com.meta.spatial.toolkit.Panel
import com.meta.spatial.toolkit.PanelRegistration
import com.meta.spatial.toolkit.PixelDisplayOptions
import com.meta.spatial.toolkit.QuadShapeOptions
import com.meta.spatial.toolkit.Transform
import com.meta.spatial.toolkit.UIPanelSettings
import com.meta.spatial.toolkit.VideoSurfacePanelRegistration
import com.meta.spatial.toolkit.Visible
import com.meta.spatial.vr.VRFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * EmbyJav VR 试验播放器：EmbyJav（2D 面板 App）把一部片交过来，在头显里沉浸播放，进度报回 Emby。
 *
 * 2026-10-29 做的最小可用版，用来和 4XVR、DeoVR 对比（docs/client/quest_players.md、docs/Quest4XVR测试.md）。
 * 画面走 VideoSurfacePanelRegistration：ExoPlayer 直接把画面交给系统合成层，不经过贴图采样，
 * 这是 8K 能流畅的前提（Meta 文档、PremiumMediaSample 的 DIRECT_TO_SURFACE）。
 * 位置摆放参考 PremiumMediaSample 的 placeInFrontOfHead（MIT 许可）。
 */
class PlayerActivity : AppSystemActivity() {
  private val scope = CoroutineScope(Dispatchers.Main)
  private val ui = PlayerUiState()

  private var request: PlayRequest? = null
  private var reporter: EmbyReporter? = null
  private lateinit var player: ExoPlayer

  private var segmentIndex = 0
  private var projection = Projection.Dome180Sbs
  private var videoEntity: Entity? = null
  private var controlsEntity: Entity? = null
  private var nextPanelId = 1000
  private var sceneReady = false
  private var tickJob: Job? = null

  override fun registerFeatures(): List<SpatialFeature> = listOf(VRFeature(this), ComposeFeature())

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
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
          }

          override fun onPlaybackStateChanged(state: Int) {
            if (state == Player.STATE_ENDED) onSegmentEnded()
            ui.buffering.value = state == Player.STATE_BUFFERING
          }

          override fun onPlayerError(error: PlaybackException) {
            ui.message.value = "播放出错：${error.errorCodeName}"
            Log.w(TAG, "播放出错", error)
          }
        })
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
    projection = req.projection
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
                    shape = QuadShapeOptions(width = 1.1f, height = 0.42f),
                    display = DpPerMeterDisplayOptions(),
                )
              },
          ))

  /** 控制面板上的按钮。 */
  private val controls =
      object : PlayerControls {
        override fun togglePlay() {
          if (player.isPlaying) player.pause() else player.play()
        }

        override fun seekBy(ms: Long) = seekTo(player.currentPosition + ms)

        override fun seekTo(ms: Long) {
          player.seekTo(ms.coerceIn(0, maxOf(0, player.duration)))
          reporter?.progress(player.currentPosition, paused = !player.isPlaying)
        }

        override fun nextSegment() {
          val req = request ?: return
          if (segmentIndex < req.segments.lastIndex) {
            reporter?.stop(player.currentPosition)
            loadSegment(segmentIndex + 1, 0)
          }
        }

        override fun cycleProjection() {
          projection = projection.next()
          showVideo()
        }

        override fun recenter() = this@PlayerActivity.recenter()

        override fun exit() = exitToEmbyJav()
      }

  /** 按当前投影建视频面板。换投影时建一个新的面板，ExoPlayer 换到新面板的画面上。 */
  private fun showVideo() {
    val req = request ?: return
    val seg = req.segments.getOrNull(segmentIndex) ?: req.segments.first()
    val id = nextPanelId++
    val shape =
        when (projection) {
          Projection.Dome180Sbs, Projection.Dome180Tb -> Equirect180ShapeOptions(radius = 50f)
          Projection.Sphere360Sbs, Projection.Sphere360Tb -> Equirect360ShapeOptions(radius = 300f)
          Projection.Flat -> {
            // 平面：3.2 米宽的大屏，高按画面比例
            val aspect = if (seg.width > 0 && seg.height > 0) seg.width.toFloat() / seg.height else 16f / 9f
            QuadShapeOptions(width = 3.2f, height = 3.2f / aspect)
          }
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
    videoEntity = Entity.create(Panel(id), Transform(), Visible(true))
    ui.projection.value = projection.label
    recenter()
  }

  private fun loadSegment(index: Int, startMs: Long) {
    val req = request ?: return
    val seg = req.segments[index]
    segmentIndex = index
    ui.segment.value = if (req.segments.size > 1) "第 ${index + 1} / ${req.segments.size} 段" else ""
    ui.hasNext.value = index < req.segments.lastIndex
    player.setMediaItem(MediaItem.fromUri(Uri.parse(seg.url)), startMs)
    player.prepare()
    player.play()
    reporter?.start(seg, startMs)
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

  /** 每半秒刷新界面上的时间；每 10 秒报一次进度（和客户端 PlaybackSession 一样的间隔）。 */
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
            delay(500)
          }
        }
  }

  /** 把画面和控制面板摆到正前方：画面朝着头的方向，控制面板在前下方 1 米。 */
  private fun recenter() {
    val head = headPose() ?: return
    val forward = head.forward().also { it.y = 0f }.normalize()
    val facing = Quaternion.lookRotation(forward)
    val videoPose =
        when (projection) {
          Projection.Flat -> Pose(head.t + forward * 3.0f, facing)
          // 球面以头为中心，朝向和头一致
          else -> Pose(head.t, facing)
        }
    videoEntity?.setComponent(Transform(videoPose))
    controlsEntity?.setComponent(
        Transform(Pose(head.t + forward * 1.0f + Vector3(0f, -0.55f, 0f), facing)))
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
    private const val CONTROLS_PANEL = 1
    private const val EMBYJAV_PACKAGE = "com.localemby.localemby"
  }
}
