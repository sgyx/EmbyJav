#include <jni.h>
#include <cmath>

#define XR_NO_PROTOTYPES
#include <openxr/openxr.h>

namespace {
template <typename T>
T load(PFN_xrGetInstanceProcAddr lookup, XrInstance instance, const char* name) {
  PFN_xrVoidFunction function = nullptr;
  if (XR_FAILED(lookup(instance, name, &function))) return nullptr;
  return reinterpret_cast<T>(function);
}

// 双眼可能用了符号相反的等价四元数，平均前先把它们放在同一半球。
XrQuaternionf centerOrientation(const XrQuaternionf& a, const XrQuaternionf& b) {
  const float dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
  const float sign = dot < 0.f ? -1.f : 1.f;
  XrQuaternionf q{a.x + sign * b.x, a.y + sign * b.y, a.z + sign * b.z, a.w + sign * b.w};
  const float length = std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
  if (!std::isfinite(length) || length < 0.001f) return {};
  return {q.x / length, q.y / length, q.z / length, q.w / length};
}
}  // namespace

extern "C" JNIEXPORT jfloatArray JNICALL
Java_com_localemby_vrplayer_RenderViewPose_locateStereoView(
    JNIEnv* env, jobject, jlong instanceHandle, jlong sessionHandle, jlong lookupHandle,
    jlong predictedDisplayTime) {
  const auto instance = reinterpret_cast<XrInstance>(instanceHandle);
  const auto session = reinterpret_cast<XrSession>(sessionHandle);
  const auto lookup = reinterpret_cast<PFN_xrGetInstanceProcAddr>(lookupHandle);
  const auto createSpace = load<PFN_xrCreateReferenceSpace>(lookup, instance, "xrCreateReferenceSpace");
  const auto destroySpace = load<PFN_xrDestroySpace>(lookup, instance, "xrDestroySpace");
  const auto locateViews = load<PFN_xrLocateViews>(lookup, instance, "xrLocateViews");
  if (!createSpace || !destroySpace || !locateViews) return nullptr;

  // 与 PlayerActivity 的 LOCAL_FLOOR 一致。临时空间随本次查询释放，避免跨会话保留它。
  XrReferenceSpaceCreateInfo spaceInfo{XR_TYPE_REFERENCE_SPACE_CREATE_INFO};
  spaceInfo.referenceSpaceType = XR_REFERENCE_SPACE_TYPE_LOCAL_FLOOR;
  spaceInfo.poseInReferenceSpace.orientation.w = 1.f;
  XrSpace space = XR_NULL_HANDLE;
  if (XR_FAILED(createSpace(session, &spaceInfo, &space))) return nullptr;

  XrViewLocateInfo info{XR_TYPE_VIEW_LOCATE_INFO};
  info.viewConfigurationType = XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO;
  info.displayTime = predictedDisplayTime;
  info.space = space;
  XrViewState state{XR_TYPE_VIEW_STATE};
  XrView views[2] = {{XR_TYPE_VIEW}, {XR_TYPE_VIEW}};
  uint32_t count = 0;
  const XrResult result = locateViews(session, &info, &state, 2, &count, views);
  destroySpace(space);
  if (XR_FAILED(result) || count != 2 || !(state.viewStateFlags & XR_VIEW_STATE_ORIENTATION_VALID_BIT)) {
    return nullptr;
  }

  const auto& a = views[0].pose;
  const auto& b = views[1].pose;
  const auto q = centerOrientation(a.orientation, b.orientation);
  const jfloat values[] = {(a.position.x + b.position.x) * 0.5f,
                           (a.position.y + b.position.y) * 0.5f,
                           (a.position.z + b.position.z) * 0.5f,
                           q.w, q.x, q.y, q.z, static_cast<jfloat>(state.viewStateFlags)};
  jfloatArray output = env->NewFloatArray(8);
  if (output) env->SetFloatArrayRegion(output, 0, 8, values);
  return output;
}
