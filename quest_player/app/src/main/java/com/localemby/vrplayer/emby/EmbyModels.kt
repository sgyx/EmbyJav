package com.localemby.vrplayer.emby

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

/**
 * Emby 返回的条目，照抄 client/lib/emby/models.dart 的 EmbyItem：只留用得到的字段，字段名大小写和 Emby 一致。
 * 取错字段不报错，只是卡片上没番号（CLAUDE.md 高风险区域），改字段前先对照 Dart 那份。
 */
data class EmbyItem(
    val id: String,
    val name: String,
    val type: String,
    val originalTitle: String? = null,
    /** 番号：JavSP 写进 NFO 的 uniqueid type="num"，Emby 存成外部 ID（硬约束 2）。 */
    val code: String? = null,
    val actors: List<String> = emptyList(),
    val cast: List<EmbyPerson> = emptyList(),
    val studios: List<String> = emptyList(),
    val tags: List<String> = emptyList(),
    val imageTags: Map<String, String> = emptyMap(),
    val backdropTags: List<String> = emptyList(),
    val positionTicks: Long = 0,
    val played: Boolean = false,
    val playCount: Int = 0,
    val lastPlayed: Instant? = null,
    /** 剧集（多段片）里还没看的分段数。 */
    val unplayedCount: Int? = null,
    /** 剧集（多段片）的分段总数。 */
    val childCount: Int? = null,
    val runTimeTicks: Long = 0,
    val indexNumber: Int? = null,
    val collectionType: String? = null,
    /** 文件路径（影片）或文件夹路径（剧集），用来识别 `-C`、`-4K` 等版本后缀。 */
    val path: String? = null,
    val dateCreated: Instant? = null,
    val premiereDate: Instant? = null,
    val seriesId: String? = null,
) {
  /** 多段片 = Emby 剧集（硬约束 3）。 */
  val isMultiPart: Boolean
    get() = type == "Series"

  /** 续播位置（毫秒）。1 tick = 100 纳秒，毫秒 = tick / 10000。 */
  val resumePositionMs: Long
    get() = positionTicks / 10_000

  val runTimeMs: Long
    get() = runTimeTicks / 10_000

  /** 卡片上显示的番号：优先用外部 ID，没有时用名称。 */
  val displayCode: String
    get() = (code ?: name).uppercase()

  companion object {
    fun fromJson(j: JSONObject): EmbyItem {
      val userData = j.optJSONObject("UserData") ?: JSONObject()
      val providerIds = j.optJSONObject("ProviderIds") ?: JSONObject()
      val people = j.objects("People").filter { it.str("Type") == "Actor" }
      return EmbyItem(
          id = j.getString("Id"),
          name = j.str("Name") ?: "",
          type = j.str("Type") ?: "",
          originalTitle = j.str("OriginalTitle"),
          // 大多数是小写 num，个别 NFO 写成 Num，两个都认
          code = providerIds.str("num") ?: providerIds.str("Num"),
          actors = people.map { it.getString("Name") },
          cast =
              people.map {
                EmbyPerson(
                    id = it.str("Id") ?: "",
                    name = it.getString("Name"),
                    imageTag = it.str("PrimaryImageTag"),
                )
              },
          studios = j.objects("Studios").map { it.getString("Name") },
          // Emby 4.8 起标签在 TagItems，旧版本是 Tags；类型（Genres）也算标签。去重保序，和 Dart 的 Set 字面量一样
          tags =
              LinkedHashSet<String>()
                  .apply {
                    j.objects("TagItems").forEach { add(it.getString("Name")) }
                    addAll(j.strings("Tags"))
                    addAll(j.strings("Genres"))
                  }
                  .toList(),
          imageTags =
              j.optJSONObject("ImageTags")?.let { o ->
                o.keys().asSequence().mapNotNull { k -> o.str(k)?.let { k to it } }.toMap()
              } ?: emptyMap(),
          backdropTags = j.strings("BackdropImageTags"),
          positionTicks = userData.long("PlaybackPositionTicks") ?: 0,
          played = userData.optBoolean("Played", false),
          playCount = userData.long("PlayCount")?.toInt() ?: 0,
          lastPlayed = parseEmbyDate(userData.str("LastPlayedDate")),
          unplayedCount = userData.long("UnplayedItemCount")?.toInt(),
          childCount = (j.long("RecursiveItemCount") ?: j.long("ChildCount"))?.toInt(),
          runTimeTicks = j.long("RunTimeTicks") ?: 0,
          indexNumber = j.long("IndexNumber")?.toInt(),
          collectionType = j.str("CollectionType"),
          path = j.str("Path"),
          dateCreated = parseEmbyDate(j.str("DateCreated")),
          premiereDate = parseEmbyDate(j.str("PremiereDate")),
          seriesId = j.str("SeriesId"),
      )
    }

    /** 列表接口有的回 `{Items: [...]}`，有的（Views 以外的少数）直接回数组。 */
    fun listFrom(body: Any?): List<EmbyItem> {
      val arr =
          when (body) {
            is JSONObject -> body.optJSONArray("Items") ?: JSONArray()
            is JSONArray -> body
            else -> JSONArray()
          }
      return List(arr.length()) { fromJson(arr.getJSONObject(it)) }
    }
  }
}

/** 作品里的一位演员。头像用 `/Items/{id}/Images/Primary` 取；[imageTag] 为 null 表示 Emby 里没头像。 */
data class EmbyPerson(val id: String, val name: String, val imageTag: String? = null)

/** 一次播放需要的信息：直传地址和上报进度用的会话标识（对应 Dart 的 PlaybackTicket）。 */
data class PlaybackTicket(
    val itemId: String,
    val mediaSourceId: String,
    val playSessionId: String,
    val url: String,
    val container: String,
    val size: Long,
    val externalSubtitles: List<ExternalSubtitle> = emptyList(),
    val videoCodec: String = "",
    val videoWidth: Int = 0,
    val videoHeight: Int = 0,
    val runTimeTicks: Long = 0,
) {
  val runTimeMs: Long
    get() = runTimeTicks / 10_000

  /** 带扩展名的直传地址（`/stream.mp4?…`）：播放器按扩展名认格式，Quest 实测用的就是这种。 */
  val urlWithExtension: String
    get() {
      val ext = container.split(',').first()
      if (ext.isEmpty()) return url
      val q = url.indexOf('?')
      return if (q < 0) "$url.$ext" else "${url.substring(0, q)}.$ext${url.substring(q)}"
    }

  companion object {
    /**
     * 解析 `/Items/{id}/PlaybackInfo` 的返回。地址要服务器、令牌才拼得出来，交给调用方（[EmbyApi]）：
     * [streamUrl] 收 (媒体源 ID, PlaySessionId)，[subtitleUrl] 收 (媒体源 ID, 字幕序号, 格式)。
     */
    fun fromPlaybackInfo(
        itemId: String,
        body: JSONObject,
        streamUrl: (sourceId: String, playSessionId: String) -> String,
        subtitleUrl: (sourceId: String, index: Int, format: String) -> String,
    ): PlaybackTicket {
      val sources = body.objects("MediaSources")
      if (sources.isEmpty()) throw EmbyException(0, "没有可用的媒体源")
      val source = sources.first()
      val sourceId = source.getString("Id")
      val playSessionId = body.str("PlaySessionId") ?: ""
      val streams = source.objects("MediaStreams")
      val video = streams.firstOrNull { it.str("Type") == "Video" }
      return PlaybackTicket(
          itemId = itemId,
          mediaSourceId = sourceId,
          playSessionId = playSessionId,
          // 原始文件直传（Static=true）：不经过 Emby 转码
          url = streamUrl(sourceId, playSessionId),
          container = source.str("Container") ?: "",
          size = source.long("Size") ?: 0,
          videoCodec = video?.str("Codec") ?: "",
          videoWidth = video?.long("Width")?.toInt() ?: 0,
          videoHeight = video?.long("Height")?.toInt() ?: 0,
          runTimeTicks = source.long("RunTimeTicks") ?: 0,
          externalSubtitles =
              streams
                  .filter {
                    it.str("Type") == "Subtitle" &&
                        it.optBoolean("IsExternal", false) &&
                        it.opt("IsTextSubtitleStream") != false
                  }
                  .map { externalSubtitle(it, sourceId, subtitleUrl) },
      )
    }

    /** 外挂字幕由 Emby 按原格式提供：`/Videos/{id}/{媒体源}/Subtitles/{序号}/Stream.{格式}`。 */
    private fun externalSubtitle(
        stream: JSONObject,
        sourceId: String,
        subtitleUrl: (String, Int, String) -> String,
    ): ExternalSubtitle {
      val index = stream.getInt("Index")
      val format =
          when (val codec = (stream.str("Codec") ?: "srt").lowercase()) {
            "subrip", "srt" -> "srt"
            "ass", "ssa" -> "ass"
            "webvtt", "vtt" -> "vtt"
            else -> codec
          }
      val language = stream.str("Language")
      return ExternalSubtitle(
          index = index,
          url = subtitleUrl(sourceId, index, format),
          label = stream.str("DisplayTitle") ?: stream.str("Title") ?: language ?: "外挂字幕",
          language = language,
          isDefault = stream.optBoolean("IsDefault", false),
      )
    }
  }
}

/** Emby 识别到的一条外挂字幕（视频旁边的同名 `.srt` 这类）。内嵌字幕播放器自己认，不在这里。 */
data class ExternalSubtitle(
    val index: Int,
    val url: String,
    val label: String,
    val language: String? = null,
    val isDefault: Boolean = false,
) {
  /** 中文字幕优先作为默认加载的那条。 */
  val isChinese: Boolean
    get() {
      val lang = (language ?: "").lowercase()
      return lang in CHINESE_LANGS || label.contains('中') || label.lowercase().contains("chinese")
    }

  private companion object {
    val CHINESE_LANGS =
        setOf("chi", "zho", "zh", "chs", "cht", "zh-cn", "zh-tw", "zh-hans", "zh-hant")
  }
}

// ---- JSON 小工具 ----
// 不用 org.json 的 optString：安卓自带的那份遇到 JSON null 会返回字符串 "null"，番号会变成「NULL」。

internal fun JSONObject.str(key: String): String? {
  val v = opt(key)
  return if (v == null || v == JSONObject.NULL) null else v.toString()
}

internal fun JSONObject.long(key: String): Long? = (opt(key) as? Number)?.toLong()

internal fun JSONObject.objects(key: String): List<JSONObject> {
  val arr = optJSONArray(key) ?: return emptyList()
  return (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }
}

internal fun JSONObject.strings(key: String): List<String> {
  val arr = optJSONArray(key) ?: return emptyList()
  return (0 until arr.length()).mapNotNull { i ->
    arr.opt(i).takeIf { it != null && it != JSONObject.NULL }?.toString()
  }
}

/**
 * Emby 的时间是 `2024-05-01T12:00:00.0000000Z`（7 位小数）。和 Dart 的 DateTime.tryParse 一样宽松：
 * 带时区的按时区，不带的按本机时区，只有日期的按当天零点；认不出返回 null，不抛错。
 */
fun parseEmbyDate(raw: String?): Instant? {
  if (raw.isNullOrBlank()) return null
  val s = raw.trim()
  return runCatching { Instant.parse(s) }.getOrNull()
      ?: runCatching { OffsetDateTime.parse(s).toInstant() }.getOrNull()
      ?: runCatching { LocalDateTime.parse(s).atZone(ZoneId.systemDefault()).toInstant() }.getOrNull()
      ?: runCatching { LocalDate.parse(s).atStartOfDay(ZoneId.systemDefault()).toInstant() }.getOrNull()
}
