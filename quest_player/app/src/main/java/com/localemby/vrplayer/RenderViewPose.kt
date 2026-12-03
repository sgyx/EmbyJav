package com.localemby.vrplayer

import com.meta.spatial.core.Pose
import com.meta.spatial.core.Quaternion
import com.meta.spatial.core.SpatialSDKExperimentalAPI
import com.meta.spatial.core.Vector3
import com.meta.spatial.runtime.Scene

/** 用 OpenXR 双眼视图摆放片库和播放界面。关追踪后运行时仍可能给渲染器提供有效的推算眼位。 */
internal object RenderViewPose {
  private val loaded = try {
    System.loadLibrary("embyjav_view_pose")
    true
  } catch (e: UnsatisfiedLinkError) {
    VrLog.w("OpenXR 双眼视图模块不可用", e)
    false
  }

  data class Sample(val pose: Pose, val flags: Int? = null) {
    val hasPosition: Boolean get() = ((flags ?: 0) and POSITION_VALID) != 0
    val positionTracked: Boolean get() = ((flags ?: 0) and POSITION_TRACKED) != 0
    val source: String get() = flags?.let { "OpenXR 双眼 flags=0x${it.toString(16)}" } ?: "SDK（双眼视图不可用）"
  }

  @OptIn(SpatialSDKExperimentalAPI::class)
  fun read(scene: Scene): Sample? {
    if (!loaded) return null
    val instance = scene.getOpenXrInstanceHandle()
    val session = scene.getOpenXrSessionHandle()
    val lookup = scene.getOpenXrGetInstanceProcAddrHandle()
    val time = scene.spatialInterface.getFrameTiming().predictedDisplayTimeNs
    if (instance == 0L || session == 0L || lookup == 0L || time <= 0L) return null
    val view = locateStereoView(instance, session, lookup, time) ?: return null
    val flags = view[7].toInt()
    val position = if (flags and POSITION_VALID != 0) Vector3(view[0], view[1], -view[2]) else Vector3(0f)
    // OpenXR 向前为 -Z，Spatial SDK 向前为 +Z。反射 Z 时四元数的 X/Y 分量也要反号。
    val pose = Pose(position, Quaternion(view[3], -view[4], -view[5], view[6]))
    return if (pose.isUsableHeadPose()) Sample(pose, flags) else null
  }

  private external fun locateStereoView(instance: Long, session: Long, lookup: Long, predictedDisplayTime: Long): FloatArray?

  private const val POSITION_VALID = 0x02
  private const val POSITION_TRACKED = 0x08
}
