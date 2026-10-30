package com.localemby.vrplayer.library

import com.localemby.vrplayer.PlayRequest
import com.localemby.vrplayer.emby.EmbyApi
import com.localemby.vrplayer.emby.EmbyItem
import com.localemby.vrplayer.emby.EmbyPerson
import java.time.Instant

/**
 * 头显里的片库，照 client/lib/library/library_repository.dart：一次读完媒体库里的全部作品（两千部左右），
 * 筛选、排序、搜索都在本地做。同番号的多个版本按外部 ID `num` 合并成一部作品。
 *
 * 只放内存，不存盘（硬约束 1）：观看记录、进度每次都以 Emby 为准，存一份副本迟早和 Emby 对不上。
 *
 * [load] 在后台线程跑，界面线程读 [works]：读完一次性换掉整份快照，读的一方不会看到一半新一半旧。
 */
class Library {
  private class Snapshot(
      val libraryId: String?,
      val works: List<Work>,
      val byItemId: Map<String, Work>,
      val loadedAt: Instant?,
  ) {
    /** 演员统计算一次缓存到下次重读片库。 */
    val actorStats: List<ActorStat> by lazy { computeActorStats(works) }
  }

  @Volatile private var snap = Snapshot(null, emptyList(), emptyMap(), null)

  val libraryId: String?
    get() = snap.libraryId

  val works: List<Work>
    get() = snap.works

  val loadedAt: Instant?
    get() = snap.loadedAt

  /** 从 Emby 读完整个媒体库（阻塞，分页 500）。失败时抛 EmbyApi 的异常，旧数据不动。 */
  fun load(api: EmbyApi, libraryId: String) {
    setItems(libraryId, api.allWorks(libraryId))
  }

  /** 直接换成这些条目（[load] 读完后调；单测也用它，不用连 Emby）。 */
  fun setItems(libraryId: String?, items: List<EmbyItem>) {
    val works = groupWorks(items)
    val byId = HashMap<String, Work>()
    for (w in works) for (v in w.versions) byId[v.item.id] = w
    snap = Snapshot(libraryId, works, byId, Instant.now())
  }

  /** 按 Emby 条目 ID 找作品；任一版本的 ID 都行。多段片的分段要用它的 seriesId 找。 */
  fun byItemId(id: String): Work? = snap.byItemId[id]

  /** 继续观看：Emby 的「看到一半」列表。多段片的分段归到所属作品，同一作品只出现一次（最近看的那条）。 */
  fun resume(api: EmbyApi, limit: Int = 40): List<ResumeEntry> {
    val libraryId = snap.libraryId ?: return emptyList()
    return resumeFrom(api.resumeItems(libraryId, limit))
  }

  /** [resume] 的归并部分，单测用。 */
  fun resumeFrom(items: List<EmbyItem>): List<ResumeEntry> {
    val seen = HashSet<String>()
    val entries = ArrayList<ResumeEntry>()
    for (item in items) {
      val work = item.seriesId?.let { byItemId(it) } ?: byItemId(item.id) ?: continue
      if (seen.add(work.key)) entries.add(ResumeEntry(work, item))
    }
    return entries
  }

  /**
   * 最近入库的作品，新的在前。[vr] 为 true 只要 VR 片，false 只要普通片，null 不管（和 Dart 一样）。
   */
  fun recentlyAdded(limit: Int = 18, vr: Boolean? = null): List<Work> =
      byAddedDesc(works.filter { if (vr == null) true else it.isVr == vr }).take(limit)

  /** 全部演员的统计，按作品数从多到少。头像取任意一部作品里带头像的那条记录。 */
  fun actorStats(): List<ActorStat> = snap.actorStats

  /** 这位演员的作品，新入库的在前（EmbyJav 演员页的默认排序）。 */
  fun worksOf(actorName: String): List<Work> = byAddedDesc(works.filter { actorName in it.actors })

  /**
   * 搜索：番号（`prdvr44`、`PRDVR-044` 都行）、演员、标题、厂牌。按发行日期新的在前（EmbyJav 搜索页的排序）。
   * 空查询返回全部。
   */
  fun search(query: String): List<Work> =
      sortedDesc(works.filter { it.matches(query) }) { it.releaseDate }

  /**
   * 片库里出现最多的番号前缀（`PRDVR`、`SIVR`、`FC2-PPV`），给番号小键盘的快捷键用。
   * 按作品数从多到少，一样多按字母序（每次打开顺序不变，按键位置才记得住）。没有数字结尾的番号不算。
   */
  fun codePrefixes(limit: Int = 12): List<String> {
    val counts = HashMap<String, Int>()
    for (w in works) {
      val prefix = codePrefix(w.code) ?: continue
      counts[prefix] = (counts[prefix] ?: 0) + 1
    }
    return counts.entries
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
        .take(limit)
        .map { it.key }
  }

  companion object {
    private val PREFIX = Regex("(.*[A-Z])-\\d+")

    /** 番号的前缀部分：`PRDVR-044` → `PRDVR`；不是「字母 + 数字」的番号返回 null。 */
    fun codePrefix(code: String): String? = PREFIX.matchEntire(codeKey(code))?.groupValues?.get(1)

    /**
     * 从哪段、哪个位置开始播（[segments] 是作品的全部分段，单文件片就是它本身）。返回 (段序号, 毫秒)。
     * 照 client/lib/ui/work_detail_page.dart 的 `_resumeSegment` / `_playInVrPlayer`：
     * 多段片从看到一半的那段开始，没有就是第一段没看的，都看完了从第一段；
     * 目标段看到一半（有进度且没标看完）就从进度处接着，否则从头。
     */
    fun resumeTarget(segments: List<EmbyItem>): Pair<Int, Long> {
      if (segments.isEmpty()) return 0 to 0L
      val target =
          if (segments.size > 1) {
            segments.firstOrNull { it.positionTicks > 0 && !it.played }
                ?: segments.firstOrNull { !it.played }
                ?: segments.first()
          } else segments.first()
      val inProgress = target.positionTicks > 0 && !target.played
      return segments.indexOf(target) to (if (inProgress) target.resumePositionMs else 0L)
    }

    /**
     * 组装交给播放器的 [PlayRequest]：每段先取 PlaybackInfo（上报进度要用各段自己的 PlaySessionId），
     * 标题用番号，投影按标签（[projectionOf]）。阻塞，放后台线程。和 EmbyJav 的 vr_handoff.dart vrPlayerUri 字段一一对应。
     *
     * [segments] 为空时用 [version] 本身（单文件片）；多段片要先 [EmbyApi.segments] 读出分段再传。
     * 服务器、令牌、用户 ID、设备 ID 都取自 [api]：设备 ID 传的是不带 `-vr` 的，EmbyReporter 自己加。
     */
    fun playRequest(
        api: EmbyApi,
        work: Work,
        version: WorkVersion,
        segments: List<EmbyItem>,
        startIndex: Int = 0,
        startMs: Long = 0,
    ): PlayRequest {
      val segs = segments.ifEmpty { listOf(version.item) }
      require(segs.none { it.isMultiPart }) { "多段片要先读出分段再播" }
      val tickets = segs.map { api.playbackInfo(it.id) }
      return PlayRequest(
          server = api.server,
          token = api.token,
          userId = api.userId,
          deviceId = api.deviceId,
          title = work.code,
          projection = projectionOf(work),
          segments =
              tickets.map { t ->
                PlayRequest.Segment(
                    itemId = t.itemId,
                    mediaSourceId = t.mediaSourceId,
                    playSessionId = t.playSessionId,
                    url = t.urlWithExtension,
                    runTimeTicks = t.runTimeTicks,
                    width = t.videoWidth,
                    height = t.videoHeight,
                    subtitles =
                        t.externalSubtitles.map {
                          PlayRequest.Subtitle(
                              url = it.url,
                              label = it.label,
                              language = it.language ?: "",
                              chinese = it.isChinese,
                          )
                        },
                )
              },
          startIndex = startIndex.coerceIn(0, segs.size - 1),
          // 毫秒 → tick（× 10000）。单位错了不报错，只表现为续播位置离谱
          startTicks = startMs * 10_000,
      )
    }

    private fun byAddedDesc(list: List<Work>): List<Work> = sortedDesc(list) { it.dateAdded }

    /** 按时间从新到旧，没有时间的排最后（和 Dart 的 _cmpDate 倒序一样）。 */
    private fun sortedDesc(list: List<Work>, time: (Work) -> Instant?): List<Work> =
        list.sortedWith(compareByDescending(nullsFirst(), time))

    private fun computeActorStats(works: List<Work>): List<ActorStat> {
      val stats = LinkedHashMap<String, ActorStat>()
      for (w in works) {
        for (person in w.cast) {
          val s = stats.getOrPut(person.name) { ActorStat(person) }
          if (s.person.imageTag == null && person.imageTag != null) s.person = person
          s.works++
          s.plays += w.playCount
          if (w.watched) s.watched++
          if (w.isVr) s.vr++
          val added = w.dateAdded
          val last = s.lastAdded
          if (added != null && (last == null || added.isAfter(last))) s.lastAdded = added
        }
      }
      return stats.values.sortedByDescending { it.works }
    }
  }
}

/** 继续观看的一项：作品，以及 Emby 记录的那个条目（单文件片本身，或多段片的某一段）。 */
class ResumeEntry(val work: Work, val item: EmbyItem) {
  val remainingMs: Long
    get() = item.runTimeMs - item.resumePositionMs

  val progress: Double
    get() = if (item.runTimeTicks == 0L) 0.0 else item.positionTicks.toDouble() / item.runTimeTicks
}

/** 一位演员在片库里的统计。 */
class ActorStat(person: EmbyPerson) {
  /** 头像取任意一部作品里带头像的那条记录。 */
  var person: EmbyPerson = person
    internal set
  var works: Int = 0
    internal set
  var watched: Int = 0
    internal set
  var plays: Int = 0
    internal set
  var vr: Int = 0
    internal set
  var lastAdded: Instant? = null
    internal set

  val name: String
    get() = person.name
}
