package com.localemby.vrplayer.emby

import java.io.IOException
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.NoRouteToHostException
import java.net.Proxy
import java.net.SocketTimeoutException
import java.net.URL
import java.net.URLEncoder
import java.net.UnknownHostException
import javax.net.ssl.SSLException
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/** 登录得到的东西。不含密码：密码只在登录那一下用（和 EmbyJav 一样不存）。 */
data class Session(val server: String, val userId: String, val token: String, val userName: String)

/**
 * Emby 接口，照抄 client/lib/emby/emby_client.dart。方法都是阻塞的，调用方放到后台线程。
 *
 * - 一律直连，不走系统代理（硬约束 5）：代理转发 Tailscale 地址会返回空的 502，看起来像服务器挂了。
 * - 认证头的 Client / Device / DeviceId 和 [com.localemby.vrplayer.EmbyReporter] 一致，Emby 后台能认出是头显在播，
 *   和 EmbyJav 的会话也不会互相顶掉。
 * - 不做缓存：片库放内存由 Library 管，图片缓存另外做。
 */
class EmbyApi(
    server: String,
    val deviceId: String,
    token: String? = null,
    userId: String? = null,
) {
  /** 形如 `http://100.x.x.x:8096`，不带结尾的 `/` 和 `/emby`。 */
  val server: String = normalizeServer(server)

  @Volatile var token: String = token ?: ""
    private set

  @Volatile var userId: String = userId ?: ""
    private set

  /** 认证头和直传地址里的设备 ID。加 `-vr` 和 EmbyReporter 一样，跟 EmbyJav 区分开。 */
  val sessionDeviceId: String
    get() = "$deviceId-vr"

  private val authHeader: String
    get() =
        buildString {
          append("Emby ")
          if (userId.isNotEmpty()) append("UserId=\"$userId\", ")
          append("Client=\"$CLIENT\", Device=\"$DEVICE\", ")
          append("DeviceId=\"$sessionDeviceId\", Version=\"$VERSION\"")
          if (token.isNotEmpty()) append(", Token=\"$token\"")
        }

  // ---- 登录 ----

  fun login(user: String, password: String): Session {
    val body =
        post(
            "/Users/AuthenticateByName",
            JSONObject().put("Username", user).put("Pw", password),
        ) as JSONObject
    token = body.getString("AccessToken")
    val u = body.getJSONObject("User")
    userId = u.getString("Id")
    return Session(server, userId, token, u.str("Name") ?: user)
  }

  /** 用已有的令牌验证一下（启动时、换了服务器地址时）。令牌失效抛 [EmbyException]（401）。 */
  fun checkSession() {
    get("/Users/$userId")
  }

  /** 退出登录：让 Emby 作废令牌；失败也无所谓（本地照样清掉）。 */
  fun logout() {
    runCatching { post("/Sessions/Logout", JSONObject()) }
    token = ""
    userId = ""
  }

  // ---- 读片库 ----

  /** 媒体库列表（「视频」「电影」等）。 */
  fun views(): List<EmbyItem> = EmbyItem.listFrom(get("/Users/$userId/Views"))

  /** 媒体库里的全部作品：单文件片是 Movie，多段片是 Series。分页读完（一页 500，走 Tailscale 时一页要几秒）。 */
  fun allWorks(libraryId: String, pageSize: Int = 500): List<EmbyItem> {
    val all = ArrayList<EmbyItem>()
    while (true) {
      val body =
          get(
              "/Users/$userId/Items",
              mapOf(
                  "ParentId" to libraryId,
                  "Recursive" to "true",
                  "IncludeItemTypes" to "Movie,Series",
                  "Fields" to WORK_FIELDS,
                  "StartIndex" to "${all.size}",
                  "Limit" to "$pageSize",
              ),
          ) as JSONObject
      val page = EmbyItem.listFrom(body)
      all.addAll(page)
      val total = body.long("TotalRecordCount")?.toInt() ?: all.size
      if (page.isEmpty() || all.size >= total) return all
    }
  }

  /** 看到一半的条目（影片或多段片的某一段），最近播放的在前。 */
  fun resumeItems(libraryId: String, limit: Int = 40): List<EmbyItem> =
      EmbyItem.listFrom(
          get(
              "/Users/$userId/Items/Resume",
              mapOf(
                  "ParentId" to libraryId,
                  "Recursive" to "true",
                  "MediaTypes" to "Video",
                  "Limit" to "$limit",
                  "Fields" to "UserData,ProviderIds",
              ),
          ))

  /** 多段片的各个分段（剧集的集）。 */
  fun segments(seriesId: String): List<EmbyItem> =
      EmbyItem.listFrom(
          get("/Shows/$seriesId/Episodes", mapOf("UserId" to userId, "Fields" to "UserData,MediaSources")))

  fun item(id: String): EmbyItem = EmbyItem.fromJson(get("/Users/$userId/Items/$id") as JSONObject)

  // ---- 播放 ----

  /** 取播放会话：媒体源 ID 和 PlaySessionId（上报进度要带上）、直传地址、宽高、外挂字幕。 */
  fun playbackInfo(itemId: String): PlaybackTicket {
    val body =
        post(
            "/Items/$itemId/PlaybackInfo",
            JSONObject(),
            mapOf("UserId" to userId, "IsPlayback" to "true", "AutoOpenLiveStream" to "false"),
        ) as? JSONObject ?: JSONObject()
    return PlaybackTicket.fromPlaybackInfo(
        itemId,
        body,
        streamUrl = { sourceId, playSessionId ->
          url(
              "/Videos/$itemId/stream",
              mapOf(
                  "Static" to "true",
                  "MediaSourceId" to sourceId,
                  "PlaySessionId" to playSessionId,
                  "DeviceId" to sessionDeviceId,
                  "api_key" to token,
              ),
          )
        },
        subtitleUrl = { sourceId, index, format ->
          url("/Videos/$itemId/$sourceId/Subtitles/$index/Stream.$format", mapOf("api_key" to token))
        },
    )
  }

  // ---- 图片地址：不带令牌（Emby 的图片不用登录），缓存键也就不含令牌 ----

  fun imageUrl(item: EmbyItem, maxWidth: Int = 400, type: String = "Primary"): String {
    val query = linkedMapOf("maxWidth" to "$maxWidth")
    item.imageTags[type]?.let { query["tag"] = it }
    query["quality"] = "90"
    return url("/Items/${item.id}/Images/$type", query)
  }

  /** 横版封面（fanart）；没有时退回竖版海报。 */
  fun backdropUrl(item: EmbyItem, maxWidth: Int = 800): String {
    val tag = item.backdropTags.firstOrNull() ?: return imageUrl(item, maxWidth)
    return url(
        "/Items/${item.id}/Images/Backdrop/0",
        mapOf("maxWidth" to "$maxWidth", "tag" to tag, "quality" to "90"),
    )
  }

  /** 演员头像；Emby 里没有头像时返回 null。 */
  fun personImageUrl(person: EmbyPerson, maxWidth: Int = 200): String? {
    if (person.id.isEmpty() || person.imageTag == null) return null
    return url(
        "/Items/${person.id}/Images/Primary",
        mapOf("maxWidth" to "$maxWidth", "tag" to person.imageTag, "quality" to "90"),
    )
  }

  // ---- 底层 ----

  private fun url(path: String, query: Map<String, String> = emptyMap()): String {
    val base = "$server/emby$path"
    if (query.isEmpty()) return base
    return base + "?" + query.entries.joinToString("&") { (k, v) -> "${enc(k)}=${enc(v)}" }
  }

  private fun get(path: String, query: Map<String, String> = emptyMap()): Any? =
      request("GET", url(path, query), null)

  private fun post(path: String, body: JSONObject, query: Map<String, String> = emptyMap()): Any? =
      request("POST", url(path, query), body.toString())

  /**
   * 发请求、解析 JSON。网络层的错误换成 [EmbyUnreachableException]（界面显示人话，不显示异常原文），
   * 服务器回了 4xx / 5xx 换成 [EmbyException]。
   */
  private fun request(method: String, url: String, body: String?): Any? {
    val conn: HttpURLConnection
    val status: Int
    try {
      conn = URL(url).openConnection(Proxy.NO_PROXY) as HttpURLConnection
      conn.requestMethod = method
      // 系统默认要等一分多钟；地址填错（比如在外面还用着内网地址）时要尽快告诉用户
      conn.connectTimeout = CONNECT_TIMEOUT_MS
      // 读片库每页 500 部，走 Tailscale 中转时一页要几秒，放宽些
      conn.readTimeout = READ_TIMEOUT_MS
      conn.setRequestProperty("X-Emby-Authorization", authHeader)
      if (token.isNotEmpty()) conn.setRequestProperty("X-Emby-Token", token)
      conn.setRequestProperty("Accept", "application/json")
      if (body != null) {
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/json")
        conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
      }
      status =
          try {
            conn.responseCode
          } catch (e: IOException) {
            // 有的 HttpURLConnection 实现遇到不带认证质询的 401 直接抛错，不给状态码
            if (e.message?.contains("authentication challenge", ignoreCase = true) == true) 401
            else throw e
          }
    } catch (e: IOException) {
      throw EmbyUnreachableException(server, reasonOf(e))
    }
    try {
      val stream = if (status >= 400) conn.errorStream else conn.inputStream
      val text = stream?.use { it.readBytes().toString(Charsets.UTF_8) } ?: ""
      if (status >= 400) throw EmbyException(status, text)
      if (text.isBlank()) return null
      return JSONTokener(text).nextValue().takeIf { it is JSONObject || it is JSONArray }
    } catch (e: IOException) {
      throw EmbyUnreachableException(server, reasonOf(e))
    } finally {
      conn.disconnect()
    }
  }

  companion object {
    /** Emby 后台「设备」里显示的应用名，和 EmbyReporter 一致。 */
    const val CLIENT = "EmbyJav VR"
    const val DEVICE = "Quest"
    const val VERSION = "0.1"

    const val CONNECT_TIMEOUT_MS = 10_000
    const val READ_TIMEOUT_MS = 60_000

    /** 作品列表要的字段，和 Dart 的 `_workFields` 一样。少了 Path 就认不出版本后缀，少了 UserData 就没有看过 / 进度。 */
    const val WORK_FIELDS =
        "ProviderIds,OriginalTitle,People,Studios,TagItems,Genres,UserData," +
            "DateCreated,PremiereDate,Path,RecursiveItemCount"

    /** 地址的规范写法：去掉结尾的 `/` 和 `/emby`，没写协议时补 `http://`。记「最近用过的地址」时也用它去重。 */
    fun normalizeServer(raw: String): String {
      var s = raw.trim().trimEnd('/')
      if (s.lowercase().endsWith("/emby")) s = s.substring(0, s.length - 5)
      if (!s.startsWith("http://") && !s.startsWith("https://")) s = "http://$s"
      return s
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    /** 认异常类型和底层错误码的英文名（安卓给的是 ECONNREFUSED 这种），不认系统语言的提示文字。 */
    internal fun reasonOf(e: Throwable): String {
      val text =
          generateSequence(e) { it.cause }.take(5).joinToString(" ") { "${it.javaClass.simpleName} ${it.message}" }
              .lowercase()
      return when {
        e is SocketTimeoutException || "timed out" in text || "etimedout" in text -> "连接超时"
        "refused" in text || "econnrefused" in text -> "对方拒绝连接，Emby 可能没在运行，或者端口不对"
        e is UnknownHostException || "unable to resolve host" in text -> "找不到这个地址"
        e is NoRouteToHostException || "unreachable" in text -> "网络不通"
        e is SSLException -> "加密连接失败，地址开头是不是应该用 http://"
        e is ConnectException -> "连不上，检查地址和端口"
        else -> "网络错误"
      }
    }
  }
}

/**
 * 连不上服务器：地址不对、网络不通、Emby 没在运行。和 [EmbyException]（服务器回了错误）分开，
 * 因为处理方式不同：连不上时要让用户换地址（在家用内网地址，在外面用 Tailscale 地址）。
 */
class EmbyUnreachableException(val server: String, val reason: String) :
    Exception("连不上 Emby（${hostOf(server)}）：$reason") {
  private companion object {
    fun hostOf(server: String) =
        runCatching { URL(server).let { if (it.port > 0) "${it.host}:${it.port}" else it.host } }
            .getOrDefault(server)
  }
}

/** Emby 回了错误。[isUnauthorized] 为真时是令牌失效或账号密码错误，要回登录页。 */
class EmbyException(val status: Int, val body: String) : Exception(describe(status, body)) {
  val isUnauthorized: Boolean
    get() = status == 401

  private companion object {
    fun describe(status: Int, body: String): String =
        when {
          status == 401 -> "登录已失效或账号密码错误"
          (status == 502 || status == 504) && body.isEmpty() ->
              "Emby 返回错误 $status：请求可能被代理拦截，或服务器不可达"
          // Emby 出错时可能返回一大段英文堆栈，只留第一行，太长再截断
          else -> {
            val line = body.lineSequence().first().trim()
            "Emby 返回错误 $status：${if (line.length > 120) line.take(120) + "…" else line}"
          }
        }
  }
}
