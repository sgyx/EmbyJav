package com.localemby.vrplayer

import com.localemby.vrplayer.emby.EmbyItem
import com.localemby.vrplayer.library.Work
import com.localemby.vrplayer.library.codeKey
import com.localemby.vrplayer.library.groupWorks
import com.localemby.vrplayer.library.projectionOf
import com.localemby.vrplayer.library.searchKey
import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * 片库规则的共用测试样例（client/test/fixtures/work_rules.json），EmbyJav 的 work_rules_fixture_test.dart 跑的是同一份。
 * 这边红了，说明 Kotlin 的规则和 Dart 的走样了：以 Dart 为准改 Work.kt。
 */
class WorkRulesFixtureTest {
  private val fixture: JSONObject by lazy {
    val root = System.getProperty("repoRoot") ?: error("单测要由 Gradle 跑（build.gradle.kts 传 repoRoot）")
    JSONObject(File(root, "client/test/fixtures/work_rules.json").readText())
  }

  @Test
  fun codeKeyCases() {
    fixture.getJSONArray("codeKey").forEachObject {
      assertEquals("输入 ${it.getString("in")}", it.getString("out"), codeKey(it.getString("in")))
    }
  }

  @Test
  fun searchKeyCases() {
    fixture.getJSONArray("searchKey").forEachObject {
      assertEquals("输入 ${it.getString("in")}", it.getString("out"), searchKey(it.getString("in")))
    }
  }

  @Test
  fun workCases() {
    val cases = fixture.getJSONArray("cases")
    assert(cases.length() > 0)
    cases.forEachObject { c -> checkCase(c) }
  }

  private fun checkCase(c: JSONObject) {
    val name = c.getString("name")
    val items = c.getJSONArray("items").mapObjects { EmbyItem.fromJson(it) }
    val works = groupWorks(items)
    val expected = c.getJSONArray("works").mapObjects { it }
    assertEquals("$name：合并出的作品", expected.map { it.getString("key") }, works.map { it.key })
    works.zip(expected).forEach { (w, e) -> checkWork("$name / ${w.key}", w, e) }
    c.getJSONArray("matches").forEachObject { m ->
      val q = m.getString("query")
      assertEquals(
          "$name：搜索「$q」",
          m.getJSONArray("keys").strings(),
          works.filter { it.matches(q) }.map { it.key },
      )
    }
  }

  private fun checkWork(r: String, w: Work, e: JSONObject) {
    assertEquals("$r code", e.getString("code"), w.code)
    assertEquals("$r 主版本", e.getString("primaryId"), w.item.id)
    val versions =
        e.getJSONArray("versions").mapObjects {
          Triple(it.getString("id"), it.getJSONArray("marks").strings(), it.getString("label"))
        }
    assertEquals(
        "$r 版本",
        versions,
        w.versions.map { v -> Triple(v.item.id, v.marks.map { dartName(it.name) }, v.label) },
    )
    assertEquals("$r isMultiPart", e.getBoolean("isMultiPart"), w.isMultiPart)
    assertEquals("$r isVr", e.getBoolean("isVr"), w.isVr)
    assertEquals("$r hasChineseSub", e.getBoolean("hasChineseSub"), w.hasChineseSub)
    assertEquals("$r is4K", e.getBoolean("is4K"), w.is4K)
    assertEquals("$r watched", e.getBoolean("watched"), w.watched)
    assertEquals("$r inProgress", e.getBoolean("inProgress"), w.inProgress)
    assertEquals("$r progress", e.getDouble("progress"), w.progress, 1e-9)
    // Kotlin 的枚举名首字母大写（Dome180Sbs），Dart 的小写（dome180Sbs）；交接时按 Dart 的名字传
    assertEquals("$r 投影", e.getString("projection"), dartName(projectionOf(w).name))
    if (e.has("tags")) assertEquals("$r 标签", e.getJSONArray("tags").strings(), w.tags)
  }

  private fun dartName(kotlinName: String) = kotlinName.replaceFirstChar { it.lowercaseChar() }

  private fun JSONArray.strings(): List<String> = List(length()) { getString(it) }

  private fun <T> JSONArray.mapObjects(f: (JSONObject) -> T): List<T> = List(length()) { f(getJSONObject(it)) }

  private fun JSONArray.forEachObject(f: (JSONObject) -> Unit) = mapObjects(f)
}
