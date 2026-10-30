package com.localemby.vrplayer.library

import android.content.Context
import android.util.Log
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import com.localemby.vrplayer.PlayRequest
import com.localemby.vrplayer.emby.EmbyApi
import com.localemby.vrplayer.emby.EmbyException
import com.localemby.vrplayer.emby.EmbyItem
import com.localemby.vrplayer.emby.EmbyUnreachableException
import com.localemby.vrplayer.emby.VrSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** 片库面板上的页。左侧导航的几页是根，作品详情、演员页压在上面，B 键一层层退回去。 */
sealed class LibPage {
  data object Login : LibPage()

  data object Home : LibPage()

  data object Vr : LibPage()

  data object All : LibPage()

  data object Actors : LibPage()

  data object Search : LibPage()

  data class Actor(val name: String) : LibPage()

  data class Detail(val work: Work) : LibPage()
}

enum class WorkSort(val label: String) {
  Added("最近加入"),
  Released("发行日期"),
  Code("番号"),
}

enum class WorkFilter(val label: String) {
  All("全部"),
  Unwatched("没看过"),
  InProgress("看到一半"),
}

/** 片库面板要显示的东西。都在主线程改，Compose 自动刷新。 */
class LibraryUiState {
  /** 页栈：最后一个是当前页。 */
  val stack = mutableStateListOf<LibPage>(LibPage.Home)
  val page: LibPage
    get() = stack.last()

  /** 正在做什么（读片库、登录中）；非空时页面上盖一层提示。 */
  val busy: MutableState<String?> = mutableStateOf(null)

  /** 读片库失败的原因（连不上、令牌失效以外的错误），给「重试」。 */
  val error: MutableState<String?> = mutableStateOf(null)

  /** 片库每读一次加一：读完以后各页按它重新取列表。 */
  val generation: MutableState<Int> = mutableStateOf(0)
  val libraryName: MutableState<String> = mutableStateOf("")
  val resume: MutableState<List<ResumeEntry>> = mutableStateOf(emptyList())

  val server: MutableState<String> = mutableStateOf("http://")
  val user: MutableState<String> = mutableStateOf("")
  val password: MutableState<String> = mutableStateOf("")
  val loginError: MutableState<String?> = mutableStateOf(null)
  val recentServers: MutableState<List<String>> = mutableStateOf(emptyList())
  val userName: MutableState<String> = mutableStateOf("")

  val query: MutableState<String> = mutableStateOf("")
  val prefixes: MutableState<List<String>> = mutableStateOf(emptyList())

  /** 全部 / VR 页的排序、筛选、每行几张（每页各自记，切页不丢）。 */
  val sort: MutableState<WorkSort> = mutableStateOf(WorkSort.Added)
  val filter: MutableState<WorkFilter> = mutableStateOf(WorkFilter.All)
  val columns: MutableState<Int> = mutableStateOf(4)

  /** 详情页：选中的版本、这个版本的分段（单文件片就是它自己，读到之前是 null）。 */
  val versionIndex: MutableState<Int> = mutableStateOf(0)
  val segments: MutableState<List<EmbyItem>?> = mutableStateOf(null)

  /**
   * 各页的滚动位置：进详情再按 B 回来时还在原处。页面离开组合时 Compose 自己记的位置就丢了，所以存在这里。
   * 键是页名（"vr"、"all"、"actor:名字"……）。
   */
  private val gridStates = mutableMapOf<String, LazyGridState>()
  private val listStates = mutableMapOf<String, LazyListState>()

  fun gridState(key: String): LazyGridState = gridStates.getOrPut(key) { LazyGridState() }

  fun listState(key: String): LazyListState = listStates.getOrPut(key) { LazyListState() }

  /** 片库重读、换了排序筛选后，旧的滚动位置没意义了。 */
  fun resetScroll() {
    gridStates.clear()
    listStates.clear()
  }

  /** 有片在播：详情页的按钮旁边提示「会停掉现在这部」。 */
  val playingTitle: MutableState<String> = mutableStateOf("")
}

/**
 * 头显里的片库：登录、读片库、各页的数据、选片后组装播放请求交给 PlayerActivity。
 *
 * 数据都从 Emby 现读，只放内存（CLAUDE.md 硬约束 1）；规则在 Work.kt / Library.kt（和 EmbyJav 共用测试样例）。
 * 网络都在 IO 线程，界面状态只在主线程改。
 */
class LibraryController(
    context: Context,
    private val scope: CoroutineScope,
    /** 选好了片：交给 PlayerActivity 播放（主线程调）。 */
    private val onPlay: (PlayRequest) -> Unit,
) {
  val ui = LibraryUiState()
  val library = Library()
  private val session = VrSession(context)
  var api: EmbyApi? = null
    private set

  private var loadJob: Job? = null
  private var detailJob: Job? = null

  /** 播过片以后进度变了：下次打开片库时在后台重读一遍。 */
  private var stale = false

  init {
    EmbyImages.init(context)
    ui.recentServers.value = session.recentServers
    ui.server.value = session.server ?: "http://"
    ui.user.value = session.userName ?: ""
  }

  /** 启动：有存着的令牌就直接读片库，没有就进登录页。 */
  fun start() {
    val restored = session.restore()
    if (restored == null) {
      toLogin(null)
    } else {
      api = restored
      ui.userName.value = session.userName ?: ""
      load()
    }
  }

  val isLoggedIn: Boolean
    get() = api != null && ui.page != LibPage.Login

  // ── 登录 ───────────────────────────────────────────────

  fun toLogin(message: String?) {
    ui.loginError.value = message
    ui.busy.value = null
    ui.stack.clear()
    ui.stack.add(LibPage.Login)
  }

  /**
   * 登录：只填了地址、没填密码时沿用存着的令牌（换内网 / Tailscale 地址不用重输密码，和 EmbyJav 一样）。
   * 不存密码。
   */
  fun login() {
    val server = EmbyApi.normalizeServer(ui.server.value)
    val user = ui.user.value.trim()
    val password = ui.password.value
    if (server.isEmpty() || server == "http://") {
      ui.loginError.value = "请填服务器地址，例如 http://192.168.1.10:8096"
      return
    }
    ui.loginError.value = null
    ui.busy.value = "登录中…"
    scope.launch {
      try {
        val ok =
            withContext(Dispatchers.IO) {
              if (password.isEmpty()) {
                val reuse = session.withServer(server) ?: throw IllegalStateException("第一次登录要填密码")
                reuse.checkSession()
                reuse
              } else {
                val a = EmbyApi(server, session.deviceId)
                a.login(user, password)
                a
              }
            }
        session.save(ok, user.ifEmpty { null })
        ui.password.value = ""
        ui.recentServers.value = session.recentServers
        ui.userName.value = session.userName ?: user
        api = ok
        load()
      } catch (e: Exception) {
        Log.w(TAG, "登录失败：${e.javaClass.simpleName}")
        ui.busy.value = null
        ui.loginError.value = e.message ?: "登录失败"
      }
    }
  }

  fun logout() {
    session.clear()
    api = null
    toLogin("已退出登录")
  }

  // ── 读片库 ─────────────────────────────────────────────

  /**
   * 读媒体库和全部作品。选库的规则和 EmbyJav 一样：上次选的 →「视频」→ 第一个（合集、播放列表不算）。
   * [quiet] = 后台刷新（播完片回来）：不盖「读取中」，读完直接换数据，读不到就算了。
   */
  fun load(quiet: Boolean = false) {
    val a = api ?: return toLogin(null)
    loadJob?.cancel()
    if (!quiet) {
      ui.error.value = null
      ui.busy.value = "读取媒体库…"
    }
    loadJob =
        scope.launch {
          try {
            val name =
                withContext(Dispatchers.IO) {
                  val views = a.views().filter { it.collectionType != "boxsets" && it.collectionType != "playlists" }
                  if (views.isEmpty()) throw IllegalStateException("Emby 里没有媒体库")
                  val saved = session.libraryId
                  val view = views.find { it.id == saved } ?: views.find { it.name == "视频" } ?: views.first()
                  session.libraryId = view.id
                  if (!quiet) withContext(Dispatchers.Main) { ui.busy.value = "读取「${view.name}」的作品…" }
                  library.load(a, view.id)
                  view.name
                }
            ui.libraryName.value = name
            ui.prefixes.value = library.codePrefixes(12)
            ui.generation.value++
            stale = false
            if (ui.page == LibPage.Login) {
              ui.stack.clear()
              ui.stack.add(LibPage.Home)
            }
            ui.busy.value = null
            refreshResume()
          } catch (e: EmbyUnreachableException) {
            if (quiet) return@launch
            // 连不上多半是地址不对（在外面还用着内网地址）：回登录页换地址，令牌还在，不用重输密码
            toLogin("${e.message}\n在家用内网地址，在外面用 Tailscale 地址；只换地址的话密码可以不填。")
          } catch (e: EmbyException) {
            if (quiet) return@launch
            if (e.isUnauthorized) toLogin("登录已失效，请重新输入密码。")
            else {
              ui.busy.value = null
              ui.error.value = e.message
            }
          } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
          } catch (e: Exception) {
            if (quiet) return@launch
            Log.w(TAG, "读片库失败", e)
            ui.busy.value = null
            ui.error.value = e.message ?: e.javaClass.simpleName
          }
        }
  }

  /** 继续观看：Emby 的「看到一半」列表（多段片归到作品）。 */
  fun refreshResume() {
    val a = api ?: return
    scope.launch {
      try {
        ui.resume.value = withContext(Dispatchers.IO) { library.resume(a) }
      } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
      } catch (e: Exception) {
        Log.w(TAG, "继续观看读不到：${e.javaClass.simpleName}")
      }
    }
  }

  /** 播过片（进度变了）。 */
  fun markStale() {
    stale = true
  }

  /** 片库面板打开时调：播过片就在后台重读，进度条、继续观看跟着更新。 */
  fun onShown() {
    if (api == null || ui.page == LibPage.Login) return
    if (stale) {
      load(quiet = true)
      // 正停在详情页：分段进度也重读
      (ui.page as? LibPage.Detail)?.let { loadSegments(it.work) }
    }
  }

  // ── 各页的数据 ──────────────────────────────────────────

  /** 全部 / VR 页的列表：筛选、排序在本地做（两千部，一次读完放内存，和 EmbyJav 一样）。 */
  fun gridWorks(vrOnly: Boolean): List<Work> {
    val list =
        library.works.filter { w ->
          (!vrOnly || w.isVr) &&
              when (ui.filter.value) {
                WorkFilter.All -> true
                WorkFilter.Unwatched -> !w.watched && !w.inProgress
                WorkFilter.InProgress -> w.inProgress
              }
        }
    return when (ui.sort.value) {
      WorkSort.Added -> list.sortedByDescending { it.dateAdded }
      WorkSort.Released -> list.sortedByDescending { it.releaseDate }
      WorkSort.Code -> list.sortedBy { codeKey(it.code) }
    }
  }

  // ── 导航 ───────────────────────────────────────────────

  /** 左侧导航：换根页。 */
  fun nav(page: LibPage) {
    if (ui.page == LibPage.Login) return
    ui.stack.clear()
    ui.stack.add(page)
  }

  fun push(page: LibPage) {
    ui.stack.add(page)
    if (page is LibPage.Detail) openDetail(page.work)
  }

  /** B 键：退一层。已经在根页（或登录页）返回 false，让 PlayerActivity 决定关片库还是退出。 */
  fun back(): Boolean {
    if (ui.stack.size <= 1) return false
    ui.stack.removeAt(ui.stack.lastIndex)
    (ui.page as? LibPage.Detail)?.let { openDetail(it.work) }
    return true
  }

  // ── 详情、播放 ──────────────────────────────────────────

  private fun openDetail(work: Work) {
    ui.versionIndex.value = 0
    loadSegments(work)
  }

  fun selectVersion(work: Work, index: Int) {
    ui.versionIndex.value = index
    loadSegments(work)
  }

  /** 读选中版本的分段（多段片）或它自己（单文件片）的最新进度：片库快照里的进度可能是播之前的。 */
  private fun loadSegments(work: Work) {
    val a = api ?: return
    val version = work.versions.getOrNull(ui.versionIndex.value) ?: work.primary
    ui.segments.value = null
    detailJob?.cancel()
    detailJob =
        scope.launch {
          try {
            ui.segments.value =
                withContext(Dispatchers.IO) {
                  if (version.item.isMultiPart) a.segments(version.item.id) else listOf(a.item(version.item.id))
                }
          } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
          } catch (e: Exception) {
            Log.w(TAG, "分段读不到：${e.javaClass.simpleName}")
            // 读不到最新进度也能播：用快照里的条目
            ui.segments.value = if (version.item.isMultiPart) emptyList() else listOf(version.item)
          }
        }
  }

  /**
   * 播放：[segmentIndex] 为 null 时照续播规则（看到一半的那段、那个位置）；[fromStart] 从第一段开头。
   * 指定了段就从那段开头（续播位置在那段时从续播位置）。
   */
  fun play(work: Work, fromStart: Boolean, segmentIndex: Int? = null) {
    val a = api ?: return
    val segs = ui.segments.value?.takeIf { it.isNotEmpty() } ?: return
    val version = work.versions.getOrNull(ui.versionIndex.value) ?: work.primary
    val (index, startMs) =
        when {
          fromStart -> 0 to 0L
          segmentIndex != null -> {
            val s = segs[segmentIndex]
            segmentIndex to (if (s.positionTicks > 0 && !s.played) s.resumePositionMs else 0L)
          }
          else -> Library.resumeTarget(segs)
        }
    ui.busy.value = "准备播放…"
    scope.launch {
      try {
        val req = withContext(Dispatchers.IO) { Library.playRequest(a, work, version, segs, index, startMs) }
        ui.busy.value = null
        stale = true
        onPlay(req)
      } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
      } catch (e: Exception) {
        Log.w(TAG, "取不到播放地址：${e.javaClass.simpleName}")
        ui.busy.value = null
        ui.error.value = "取不到播放地址：${e.message ?: e.javaClass.simpleName}"
      }
    }
  }

  // ── 搜索 ───────────────────────────────────────────────

  fun type(key: String) {
    ui.query.value = ui.query.value + key
  }

  fun backspace() {
    ui.query.value = ui.query.value.dropLast(1)
  }

  fun clearQuery() {
    ui.query.value = ""
  }

  companion object {
    private const val TAG = "EmbyJavVr"
  }
}
