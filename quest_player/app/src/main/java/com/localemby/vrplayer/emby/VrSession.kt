package com.localemby.vrplayer.emby

import android.content.Context
import java.util.UUID
import org.json.JSONArray

/**
 * 头显里自己登录的状态，照 client/lib/session_store.dart：服务器地址（含最近用过的几个）、用户名、令牌、
 * 用户 ID、本机设备 ID、选的媒体库。**不存密码**：令牌失效就回登录页重输。
 *
 * 只存「怎么连」，不存片库和观看记录（硬约束 1）。从 EmbyJav 交片过来时用的是交过来的令牌，不经过这里，
 * 也不改这里的登录。
 */
class VrSession(context: Context) {
  private val sp = context.getSharedPreferences("emby_session", Context.MODE_PRIVATE)

  /** 本机设备 ID，第一次用时生成，之后一直不变（Emby 后台按它认设备；退出登录也不换）。 */
  val deviceId: String
    get() =
        sp.getString(DEVICE_ID, null)
            ?: UUID.randomUUID().toString().also { sp.edit().putString(DEVICE_ID, it).apply() }

  val server: String?
    get() = sp.getString(SERVER, null)

  val token: String?
    get() = sp.getString(TOKEN, null)

  val userId: String?
    get() = sp.getString(USER_ID, null)

  /** 上次登录的用户名，登录页预先填上。退出登录时保留。 */
  val userName: String?
    get() = sp.getString(USER_NAME, null)

  /** 选的媒体库；只有一个视频库时登录后自动选上。 */
  var libraryId: String?
    get() = sp.getString(LIBRARY_ID, null)
    set(v) = sp.edit().apply { if (v == null) remove(LIBRARY_ID) else putString(LIBRARY_ID, v) }.apply()

  /** 最近用过的服务器地址，新的在前，最多 5 个：在家（内网）和在外面（Tailscale）来回切时点一下就能填上。 */
  val recentServers: List<String>
    get() {
      val raw = sp.getString(RECENT_SERVERS, null) ?: return emptyList()
      return runCatching {
            val arr = JSONArray(raw)
            List(arr.length()) { arr.getString(it) }
          }
          .getOrDefault(emptyList())
    }

  val isLoggedIn: Boolean
    get() = server != null && token != null && userId != null

  /** 读出已保存的登录状态；没有时返回 null。令牌是不是还有效要调用方再 [EmbyApi.checkSession]。 */
  fun restore(): EmbyApi? {
    val server = server ?: return null
    val token = token ?: return null
    val userId = userId ?: return null
    return EmbyApi(server, deviceId, token, userId)
  }

  /**
   * 换个地址沿用已有的令牌（同一台 Emby 在家用内网地址、在外面用 Tailscale 地址，令牌照样有效，不用重输密码）。
   * 没有令牌时返回 null；令牌在新地址上能不能用要调用方 [EmbyApi.checkSession]，通过了再 [save]。
   */
  fun withServer(server: String): EmbyApi? {
    val token = token ?: return null
    val userId = userId ?: return null
    return EmbyApi(server, deviceId, token, userId)
  }

  /** 登录成功后保存。[userName] 只在用密码登录时传；换地址沿用令牌时不变。 */
  fun save(api: EmbyApi, userName: String? = null) {
    // 按 EmbyJav 的规则：同一地址只留一个，新的放最前，最多 5 个。地址在 EmbyApi 里已经规范化过
    val servers = (listOf(api.server) + recentServers).distinct().take(MAX_RECENT)
    sp.edit()
        .putString(SERVER, api.server)
        .putString(USER_ID, api.userId)
        .putString(TOKEN, api.token)
        .apply { if (userName != null) putString(USER_NAME, userName) }
        .putString(RECENT_SERVERS, JSONArray(servers).toString())
        .apply()
  }

  /** 退出登录：只清令牌和用户 ID。地址、用户名、最近地址、设备 ID 留着，下次登录少输几个字。 */
  fun clear() {
    sp.edit().remove(TOKEN).remove(USER_ID).apply()
  }

  private companion object {
    const val SERVER = "server"
    const val TOKEN = "token"
    const val USER_ID = "userId"
    const val USER_NAME = "userName"
    const val DEVICE_ID = "deviceId"
    const val LIBRARY_ID = "libraryId"
    const val RECENT_SERVERS = "recentServers"
    const val MAX_RECENT = 5
  }
}
