package com.localemby.vrplayer

import com.localemby.vrplayer.emby.EmbyApi
import com.localemby.vrplayer.emby.EmbyItem
import com.localemby.vrplayer.emby.EmbyPerson
import com.localemby.vrplayer.emby.PlaybackTicket
import com.localemby.vrplayer.library.Library
import java.time.Instant
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LibraryTest {
  private fun seg(id: String, positionTicks: Long = 0, played: Boolean = false) =
      EmbyItem(id = id, name = id, type = "Episode", positionTicks = positionTicks, played = played)

  private fun movie(
      id: String,
      code: String,
      added: String? = null,
      cast: List<EmbyPerson> = emptyList(),
      tags: List<String> = emptyList(),
  ) =
      EmbyItem(
          id = id,
          name = code,
          type = "Movie",
          code = code,
          actors = cast.map { it.name },
          cast = cast,
          tags = tags,
          dateCreated = added?.let { Instant.parse(it) },
      )

  // ---- 从哪段、哪个位置开始（照 work_detail_page.dart 的 _resumeSegment / _playInVrPlayer）----

  @Test
  fun resumeTargetPicksHalfWatchedSegment() {
    val segs = listOf(seg("1", played = true), seg("2"), seg("3", positionTicks = 600_000_000))
    // 看到一半的第 3 段优先于没看的第 2 段；600_000_000 tick = 60 秒
    assertEquals(2 to 60_000L, Library.resumeTarget(segs))
  }

  @Test
  fun resumeTargetFirstUnwatchedFromStart() {
    val segs = listOf(seg("1", played = true), seg("2"), seg("3"))
    assertEquals(1 to 0L, Library.resumeTarget(segs))
  }

  @Test
  fun resumeTargetAllWatchedRestartsFirst() {
    // 看完的段即使留着进度也不续播（标了看过就从头）
    val segs = listOf(seg("1", positionTicks = 100_000, played = true), seg("2", played = true))
    assertEquals(0 to 0L, Library.resumeTarget(segs))
  }

  @Test
  fun resumeTargetSingleFile() {
    assertEquals(0 to 123L, Library.resumeTarget(listOf(seg("m", positionTicks = 1_230_000))))
    assertEquals(0 to 0L, Library.resumeTarget(listOf(seg("m", positionTicks = 1_230_000, played = true))))
    assertEquals(0 to 0L, Library.resumeTarget(emptyList()))
  }

  // ---- 番号前缀 ----

  @Test
  fun codePrefixesByCountThenAlphabet() {
    val lib = Library()
    lib.setItems(
        "lib",
        listOf(
            movie("1", "SIVR-001"),
            movie("2", "sivr_002"),
            movie("3", "PRDVR-044"),
            movie("4", "PRDVR-45"),
            movie("5", "ABP-100"),
            movie("6", "FC2-PPV-1234567"),
            movie("7", "120115_001"), // 日期番号没有字母前缀，不算
            movie("8", "SIVR-0001"), // 和 SIVR-001 是同一部，只算一次
        ),
    )
    assertEquals(listOf("PRDVR", "SIVR", "ABP", "FC2-PPV"), lib.codePrefixes())
    assertEquals(listOf("PRDVR", "SIVR"), lib.codePrefixes(limit = 2))
    assertEquals("FC2-PPV", Library.codePrefix("fc2-ppv-1234567"))
    assertNull(Library.codePrefix("120115_001"))
  }

  // ---- 片库查询 ----

  @Test
  fun resumeGroupsSegmentsIntoWork() {
    val series = EmbyItem(id = "s1", name = "MIDV-500", type = "Series", code = "MIDV-500")
    val lib = Library()
    lib.setItems("lib", listOf(series, movie("m1", "ABP-100")))
    val ep1 = EmbyItem(id = "e1", name = "1", type = "Episode", seriesId = "s1", positionTicks = 5)
    val ep2 = EmbyItem(id = "e2", name = "2", type = "Episode", seriesId = "s1", positionTicks = 5)
    val other = EmbyItem(id = "x", name = "x", type = "Movie", positionTicks = 5) // 不在这个库里
    val entries = lib.resumeFrom(listOf(ep2, movie("m1", "ABP-100"), ep1, other))
    assertEquals(listOf("MIDV-500" to "e2", "ABP-100" to "m1"), entries.map { it.work.key to it.item.id })
  }

  @Test
  fun recentlyAddedAndActorStats() {
    val a = EmbyPerson("p1", "演员甲")
    val aWithImage = EmbyPerson("p1", "演员甲", "tag")
    val lib = Library()
    lib.setItems(
        "lib",
        listOf(
            movie("1", "SIVR-001", "2025-01-01T00:00:00.0000000Z", listOf(a)),
            movie("2", "ABP-002", "2025-03-01T00:00:00.0000000Z", listOf(aWithImage)),
            movie("3", "ABP-003", null),
            movie("4", "ABP-004", "2025-02-01T00:00:00.0000000Z", tags = listOf("VR")),
        ),
    )
    assertEquals(listOf("ABP-2", "ABP-4", "SIVR-1", "ABP-3"), lib.recentlyAdded().map { it.key })
    assertEquals(listOf("ABP-4", "SIVR-1"), lib.recentlyAdded(vr = true).map { it.key })
    assertEquals(listOf("ABP-2", "ABP-3"), lib.recentlyAdded(vr = false).map { it.key })
    assertEquals(listOf("ABP-2"), lib.recentlyAdded(limit = 1).map { it.key })

    val stat = lib.actorStats().single()
    assertEquals(2, stat.works)
    assertEquals(1, stat.vr)
    assertEquals("tag", stat.person.imageTag) // 头像取带头像的那条
    assertEquals(Instant.parse("2025-03-01T00:00:00Z"), stat.lastAdded)
    assertEquals(listOf("ABP-2", "SIVR-1"), lib.worksOf("演员甲").map { it.key })
    assertEquals(listOf("SIVR-1"), lib.search("sivr1").map { it.key })
    assertEquals("ABP-2", lib.byItemId("2")?.key)
  }

  // ---- Emby 数据解析 ----

  @Test
  fun parsesItemJsonLikeDart() {
    val item =
        EmbyItem.fromJson(
            JSONObject(
                """{"Id":"1","Name":"x","Type":"Movie","ProviderIds":{"Num":"ABC-001"},
                   "OriginalTitle":null,"RecursiveItemCount":3,"ChildCount":1,
                   "UserData":{"PlaybackPositionTicks":50000,"Played":false,
                               "LastPlayedDate":"2025-01-02T03:04:05.1234567Z"},
                   "ImageTags":{"Primary":"t1"},"BackdropImageTags":["b1"]}"""))
    assertEquals("ABC-001", item.code)
    assertNull(item.originalTitle) // JSON null 不能变成字符串 "null"
    assertEquals(3, item.childCount)
    assertEquals(5L, item.resumePositionMs)
    assertEquals(Instant.parse("2025-01-02T03:04:05.1234567Z"), item.lastPlayed)
  }

  @Test
  fun playbackTicketFromPlaybackInfo() {
    val body =
        JSONObject(
            """{"PlaySessionId":"ps","MediaSources":[{"Id":"ms","Container":"mp4,mov","Size":10,
                "RunTimeTicks":36000000000,"MediaStreams":[
                  {"Type":"Video","Codec":"hevc","Width":8192,"Height":4096},
                  {"Type":"Subtitle","Index":3,"Codec":"subrip","Language":"chi","IsExternal":true,"IsTextSubtitleStream":true},
                  {"Type":"Subtitle","Index":4,"Codec":"PGSSUB","IsExternal":true,"IsTextSubtitleStream":false},
                  {"Type":"Subtitle","Index":5,"Codec":"ass","Title":"English","IsExternal":true}
                ]}]}""")
    val t =
        PlaybackTicket.fromPlaybackInfo(
            "42",
            body,
            streamUrl = { s, p -> "http://nas:8096/emby/Videos/42/stream?MediaSourceId=$s&PlaySessionId=$p" },
            subtitleUrl = { s, i, f -> "http://nas:8096/emby/Videos/42/$s/Subtitles/$i/Stream.$f" },
        )
    assertEquals("http://nas:8096/emby/Videos/42/stream.mp4?MediaSourceId=ms&PlaySessionId=ps", t.urlWithExtension)
    assertEquals(8192 to 4096, t.videoWidth to t.videoHeight)
    assertEquals(3_600_000L, t.runTimeMs)
    // 图片字幕（PGS）不算外挂文本字幕；没写 IsTextSubtitleStream 的算
    assertEquals(listOf(3, 5), t.externalSubtitles.map { it.index })
    assertEquals("http://nas:8096/emby/Videos/42/ms/Subtitles/3/Stream.srt", t.externalSubtitles[0].url)
    assertEquals(listOf(true, false), t.externalSubtitles.map { it.isChinese })
  }

  @Test
  fun apiUrlsAndServerNormalizing() {
    assertEquals("http://nas:8096", EmbyApi.normalizeServer(" nas:8096/emby/ "))
    assertEquals("https://nas", EmbyApi.normalizeServer("https://nas/"))
    val api = EmbyApi("nas:8096", "dev", "tk", "u")
    val item =
        EmbyItem(id = "9", name = "x", type = "Movie", imageTags = mapOf("Primary" to "t"), backdropTags = listOf("b"))
    // 图片地址不带令牌
    assertEquals("http://nas:8096/emby/Items/9/Images/Primary?maxWidth=400&tag=t&quality=90", api.imageUrl(item))
    assertEquals("http://nas:8096/emby/Items/9/Images/Backdrop/0?maxWidth=800&tag=b&quality=90", api.backdropUrl(item))
    assertEquals(
        "http://nas:8096/emby/Items/9/Images/Primary?maxWidth=300&quality=90",
        api.backdropUrl(item.copy(imageTags = emptyMap(), backdropTags = emptyList()), maxWidth = 300),
    )
    assertNull(api.personImageUrl(EmbyPerson("p", "x")))
    assertEquals(
        "http://nas:8096/emby/Items/p/Images/Primary?maxWidth=200&tag=t&quality=90",
        api.personImageUrl(EmbyPerson("p", "x", "t")),
    )
  }

  @Test
  fun projectionNamesMatchDart() {
    // EmbyJav 交片时按 Dart 的名字传投影；Kotlin 枚举名首字母小写后必须能被 Projection.from 认回来
    for (p in Projection.entries) {
      assertEquals(p, Projection.from(p.name.replaceFirstChar { it.lowercaseChar() }))
    }
  }
}
