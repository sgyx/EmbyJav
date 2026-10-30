package com.localemby.vrplayer.library

import com.localemby.vrplayer.Projection
import com.localemby.vrplayer.emby.EmbyItem
import com.localemby.vrplayer.emby.EmbyPerson
import java.time.Instant
import java.time.ZoneOffset

/*
 * 片库规则，逐条照抄 client/lib/library/work.dart 和 client/lib/ui/vr_actions.dart 的 projectionOf。
 * 两边必须一模一样：同一部片在 EmbyJav 和头显里合并方式、角标、投影不一样会让人以为数据坏了。
 * 共用测试样例 client/test/fixtures/work_rules.json 两边都跑（WorkRulesFixtureTest、work_rules_fixture_test.dart），
 * 改这里的规则前先改样例、让 Dart 那边也过。
 *
 * 正则的细节都按 Dart（JavaScript 语义）来，不能直接写 Java 的 \s、. 和 $：
 * - Dart 的 \s 认 Unicode 空白（含全角空格 U+3000），Java 默认只认 ASCII，番号里夹个全角空格两边结果就不同；
 *   开 Java 的 Unicode 模式又会让 \d 认全角数字，所以这里把 Dart 的空白字符逐个列出来。
 * - Java 的 . 不匹配 U+0085，Dart 匹配；Java 的 $ 还能匹配结尾换行前。所以整串匹配一律用 matchEntire。
 */

/** Dart（JavaScript）正则里 \s 认的空白字符，放在字符类里用。 */
private const val WS =
    "\\t\\n\\u000B\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF"

/** Dart 正则里 . 不匹配的字符（行终止符）。 */
private const val NOT_LINE_END = "[^\\n\\r\\u2028\\u2029]"

/** Dart 的 String.trim 去掉的空白：\s 那些再加 U+0085。 */
private fun dartTrim(s: String): String = s.trim { it == '\u0085' || it.isDartSpace() }

/** 和 [WS] 是同一组字符。 */
private fun Char.isDartSpace(): Boolean =
    this in '\u0009'..'\u000D' ||
        this == ' ' ||
        this == '\u00A0' ||
        this == '\u1680' ||
        this in '\u2000'..'\u200A' ||
        this == '\u2028' ||
        this == '\u2029' ||
        this == '\u202F' ||
        this == '\u205F' ||
        this == '\u3000' ||
        this == '\uFEFF'

private val SEPARATORS = Regex("[_$WS]+")
private val CODE_TAIL = Regex("($NOT_LINE_END*[A-Z])-?0*(\\d+)")
private val KEY_PARTS = Regex("($NOT_LINE_END*[A-Z])-(\\d+)")
private val NOT_ALNUM = Regex("[^A-Z0-9]")
private val TOKEN_SPLIT = Regex("[-$WS.]+")
private val LOOKS_LIKE_CODE = Regex("[A-Za-z0-9${WS}_-]+")

/**
 * 比较、搜索用的番号：大写，`_` 和空格换成 `-`，数字部分去掉前导零。
 * `prdvr-44`、`PRDVR-044`、`PRDVR_044` 都是 `PRDVR-44`。
 */
fun codeKey(raw: String): String {
  val s = dartTrim(raw).uppercase().replace(SEPARATORS, "-")
  val m = CODE_TAIL.matchEntire(s) ?: return s
  return "${m.groupValues[1]}-${m.groupValues[2]}"
}

/** 在文件名里找番号：前缀和数字之间可有可无连字符，数字前可多可少零。 */
private fun codePattern(code: String): Regex {
  val key = codeKey(code)
  val m = KEY_PARTS.matchEntire(key) ?: return Regex(Regex.escape(key))
  return Regex(Regex.escape(m.groupValues[1]) + "[-$WS]?0*" + m.groupValues[2] + "(?!\\d)")
}

/** 搜索用：只留字母和数字（`PRDVR-44` → `PRDVR44`）。 */
fun searchKey(raw: String): String = codeKey(raw).replace(NOT_ALNUM, "")

enum class VersionMark(val label: String) {
  ChineseSub("中文字幕"),
  Uncensored("无码"),
  FourK("4K"),
}

/** 同一部作品的一个版本：一个 Emby 条目（单文件片是 Movie，多段片是 Series）。 */
class WorkVersion(val item: EmbyItem, val code: String) {
  /** 版本标记，从文件夹或文件名里番号后面的后缀识别：中文字幕、无码、4K。顺序固定（中文字幕、无码、4K）。 */
  val marks: Set<VersionMark> = marksOf(item, code)

  val label: String
    get() = if (marks.isEmpty()) "原版" else marks.joinToString(" ") { it.label }

  private companion object {
    fun marksOf(item: EmbyItem, code: String): Set<VersionMark> {
      val path = (item.path ?: "").replace('\\', '/')
      val name = path.split('/').lastOrNull { it.isNotEmpty() } ?: ""
      // 剧集的路径是文件夹，名字里的点不是扩展名
      val stem =
          if (name.contains('.') && !item.isMultiPart) name.substring(0, name.lastIndexOf('.'))
          else name
      val upper = stem.uppercase().replace('_', '-')
      // 只看番号后面的部分（`ABF-007-C`、`cawd-186-4K`）。番号在名字里可能少了前导零（`PRDVR-44`）
      val match = codePattern(code).find(upper)
      val rest = if (match == null) upper else upper.substring(match.range.last + 1)
      val tokens = rest.split(TOKEN_SPLIT).filter { it.isNotEmpty() }.toSet()
      return buildSet {
        if ("C" in tokens || "CH" in tokens) add(VersionMark.ChineseSub)
        if ("UC" in tokens || "U" in tokens) add(VersionMark.Uncensored)
        if ("4K" in tokens || "2160P" in tokens) add(VersionMark.FourK)
      }
    }
  }
}

/** 一部作品：同一个番号的所有版本合在一起，界面上就是一张卡片。 */
class Work(val key: String, versions: List<WorkVersion>) {
  /** 第一个是主版本：资料最全、优先中文字幕版。卡片和详情页的信息取自它。同分时保持原来的顺序。 */
  val versions: List<WorkVersion> = versions.sortedByDescending(::score)

  val primary: WorkVersion
    get() = versions.first()

  val item: EmbyItem
    get() = primary.item

  val code: String
    get() = primary.code.uppercase()

  val title: String?
    get() = item.originalTitle

  val actors: List<String>
    get() = item.actors

  val cast: List<EmbyPerson>
    get() = item.cast

  val studios: List<String>
    get() = item.studios

  /** 所有版本的标签合在一起，去重保序。 */
  val tags: List<String> by lazy { LinkedHashSet<String>().apply { versions.forEach { addAll(it.item.tags) } }.toList() }

  val releaseDate: Instant?
    get() = item.premiereDate

  /** 最晚入库的那个版本的入库时间。 */
  val dateAdded: Instant?
    get() = latest(versions.map { it.item.dateCreated })

  val lastPlayed: Instant?
    get() = latest(versions.map { it.item.lastPlayed })

  val playCount: Int
    get() = versions.sumOf { it.item.playCount }

  val runTimeMs: Long
    get() = item.runTimeMs

  val isMultiPart: Boolean
    get() = versions.any { it.item.isMultiPart }

  /** VR：番号前缀含 VR（DSVR、KAVR、SIVR…），或者带 VR 标签。 */
  val isVr: Boolean
    get() = code.split('-').first().contains("VR") || tags.any { it.uppercase() == "VR" }

  val hasChineseSub: Boolean
    get() =
        versions.any { VersionMark.ChineseSub in it.marks } ||
            tags.any { it.contains("中文字幕") || it.contains("内嵌字幕") || it.contains("內嵌字幕") }

  val is4K: Boolean
    get() = versions.any { VersionMark.FourK in it.marks } || tags.contains("4K")

  val watched: Boolean
    get() = versions.any { if (it.item.isMultiPart) it.item.unplayedCount == 0 else it.item.played }

  val inProgress: Boolean
    get() =
        !watched &&
            versions.any {
              val i = it.item
              if (i.isMultiPart) (i.unplayedCount ?: 0) < (i.childCount ?: 0) || i.positionTicks > 0
              else i.positionTicks > 0
            }

  /** 看到一半时的进度（0～1），卡片上的进度条用。多段片按看完的段数算。 */
  val progress: Double
    get() {
      val i = item
      if (i.isMultiPart) {
        val total = i.childCount ?: 0
        return if (total == 0) 0.0 else (total - (i.unplayedCount ?: total)).toDouble() / total
      }
      return if (i.runTimeTicks == 0L) 0.0 else i.positionTicks.toDouble() / i.runTimeTicks
    }

  /** 发行年份。Emby 的日期带 Z，Dart 按 UTC 取年份，这里也按 UTC。 */
  val year: Int?
    get() = releaseDate?.atZone(ZoneOffset.UTC)?.year

  fun matches(query: String): Boolean {
    val q = dartTrim(query)
    if (q.isEmpty()) return true
    // 只有纯字母数字的输入才按番号比对；中文、日文输入（演员名、标题）不参与，
    // 否则「演员 B」会被简化成「B」，命中所有带 B 的番号。
    val key = searchKey(q)
    if (LOOKS_LIKE_CODE.matches(q) && key.isNotEmpty() && versions.any { searchKey(it.code).contains(key) }) {
      return true
    }
    val lower = q.lowercase()
    return actors.any { it.lowercase().contains(lower) } ||
        (title ?: "").lowercase().contains(lower) ||
        studios.any { it.lowercase().contains(lower) }
  }

  private companion object {
    fun score(v: WorkVersion): Int =
        (if (v.item.actors.isNotEmpty()) 100 else 0) +
            (if (VersionMark.ChineseSub in v.marks) 10 else 0) +
            (if (v.marks.isEmpty()) 5 else 0) +
            (if (VersionMark.FourK in v.marks) 1 else 0)

    /** 最晚的时间；一样晚时取先出现的（和 Dart 的 fold 一样）。 */
    fun latest(times: List<Instant?>): Instant? =
        times.filterNotNull().fold(null as Instant?) { a, b -> if (a == null || b.isAfter(a)) b else a }
  }
}

/** 把 Emby 条目按番号归并成作品。番号读外部 ID `num`，没有时退回名称（硬约束 2）。顺序按每个番号第一次出现。 */
fun groupWorks(items: Iterable<EmbyItem>): List<Work> {
  val groups = LinkedHashMap<String, MutableList<WorkVersion>>()
  for (item in items) {
    val code = item.code ?: item.name
    groups.getOrPut(codeKey(code)) { mutableListOf() }.add(WorkVersion(item, code))
  }
  return groups.map { (key, versions) -> Work(key, versions) }
}

/**
 * 投影按标签判断（docs/emby/library_conventions.md：默认 180° 左右分屏，例外的片打标签）。普通片是平面。
 * 照抄 client/lib/ui/vr_actions.dart 的 projectionOf。
 */
fun projectionOf(work: Work): Projection {
  if (!work.isVr) return Projection.Flat
  val tags = work.tags.map { it.uppercase().replace('_', '-') }.toSet()
  val is360 = tags.any { it.startsWith("VR360") || it == "360" }
  val topBottom = tags.any { it.endsWith("-TB") || it == "TB" }
  return when {
    is360 && topBottom -> Projection.Sphere360Tb
    is360 -> Projection.Sphere360Sbs
    topBottom -> Projection.Dome180Tb
    else -> Projection.Dome180Sbs
  }
}
