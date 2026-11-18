package com.localemby.vrplayer.library

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.localemby.vrplayer.Accent
import com.localemby.vrplayer.CellBg
import com.localemby.vrplayer.Dim
import com.localemby.vrplayer.Ink
import com.localemby.vrplayer.Line
import com.localemby.vrplayer.Muted
import com.localemby.vrplayer.OnAccent
import com.localemby.vrplayer.emby.EmbyItem
import java.time.ZoneId
import kotlinx.coroutines.launch
import java.time.format.DateTimeFormatter

/**
 * 头显里的片库面板：一块大面板，里面自己切页（docs/client/quest_vr_app.md 第 4.4 节）。
 * 不用 Activity 面板（官方性能表里 2 块就掉帧）、不每张海报一块面板（合成层每帧最多 16 层）。
 *
 * 大小按头显定：面板 [LIBRARY_WIDTH_DP] × [LIBRARY_HEIGHT_DP] dp，放在 1.8 米外约占视野 60°；
 * 正文不小于 18 sp、可点区域不小于 48 dp（Meta 设计规范）。配色和控制条一样是「暗房画廊」：墨黑底、香槟金强调。
 * 封面用横版（Emby 的 Backdrop，JavSP 刮的 fanart）：Skybox 连 Emby 时强制裁成竖版，被用户点名抱怨过。
 */
const val LIBRARY_WIDTH_DP = 1280
const val LIBRARY_HEIGHT_DP = 800

private val PanelBg = Color(0xF50E0D0C)
private val NavBg = Color(0xFF151413)

@Composable
fun LibraryPanel(lib: LibraryController) {
  val ui = lib.ui
  Box(
      Modifier.fillMaxSize()
          .clip(RoundedCornerShape(28.dp))
          .background(PanelBg)
          .border(1.dp, Line, RoundedCornerShape(28.dp)),
  ) {
    val page = ui.page
    if (page == LibPage.Login) {
      LoginPage(lib)
    } else {
      Row(Modifier.fillMaxSize()) {
        NavRail(lib)
        Box(Modifier.weight(1f).fillMaxHeight().padding(start = 28.dp, end = 28.dp, top = 24.dp)) {
          // 读片库之前各页都是空的：只在读完以后画
          ui.generation.value
          when (page) {
            LibPage.Home -> HomePage(lib)
            LibPage.Vr -> GridPage(lib, "VR", vrOnly = true)
            LibPage.All -> GridPage(lib, "全部", vrOnly = false)
            LibPage.Actors -> ActorsPage(lib)
            LibPage.Search -> SearchPage(lib)
            is LibPage.Actor -> ActorPage(lib, page.name)
            is LibPage.Detail -> DetailPage(lib, page.work)
            LibPage.Login -> {}
          }
        }
      }
    }
    ui.error.value?.let { msg -> ErrorBanner(msg, onRetry = { lib.load() }, onClose = { ui.error.value = null }) }
    ui.busy.value?.let { Busy(it) }
  }
}

// ── 导航 ───────────────────────────────────────────────────

@Composable
private fun NavRail(lib: LibraryController) {
  val ui = lib.ui
  val root = ui.stack.first()
  Column(Modifier.width(220.dp).fillMaxHeight().background(NavBg).padding(vertical = 26.dp, horizontal = 16.dp)) {
    Text("EmbyJav", color = Accent, fontSize = 26.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(start = 12.dp))
    Text(
        ui.libraryName.value.ifEmpty { "片库" },
        color = Muted,
        fontSize = 16.sp,
        modifier = Modifier.padding(start = 12.dp, top = 2.dp, bottom = 22.dp),
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
    NavItem("首页", root == LibPage.Home) { lib.nav(LibPage.Home) }
    NavItem("VR", root == LibPage.Vr) { lib.nav(LibPage.Vr) }
    NavItem("全部", root == LibPage.All) { lib.nav(LibPage.All) }
    NavItem("演员", root == LibPage.Actors) { lib.nav(LibPage.Actors) }
    NavItem("搜索", root == LibPage.Search) { lib.nav(LibPage.Search) }
    Spacer(Modifier.weight(1f))
    // 没在播片时片库收不起来，X 是把它重新摆到眼前（PlayerActivity.toggleLibrary）
    Text(
        (if (ui.playingTitle.value.isEmpty()) "按 X 把片库摆到眼前" else "按 X 收起片库") + "\nB 返回上一层",
        color = Dim,
        fontSize = 15.sp,
        lineHeight = 22.sp,
        modifier = Modifier.padding(start = 12.dp, bottom = 12.dp),
    )
    Text(
        "退出登录 ${ui.userName.value}",
        color = Muted,
        fontSize = 15.sp,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier.fillMaxWidth().clickable { lib.logout() }.padding(12.dp),
    )
  }
}

@Composable
private fun NavItem(label: String, selected: Boolean, onClick: () -> Unit) {
  Text(
      label,
      color = if (selected) OnAccent else Ink,
      fontSize = 21.sp,
      fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
      modifier =
          Modifier.fillMaxWidth()
              .padding(vertical = 3.dp)
              .clip(RoundedCornerShape(14.dp))
              .background(if (selected) Accent else Color.Transparent)
              .clickable(onClick = onClick)
              .padding(horizontal = 16.dp, vertical = 13.dp),
  )
}

// ── 首页 ───────────────────────────────────────────────────

@Composable
private fun HomePage(lib: LibraryController) {
  val ui = lib.ui
  val vrRecent = remember(ui.generation.value) { lib.library.recentlyAdded(18, vr = true) }
  val flatRecent = remember(ui.generation.value) { lib.library.recentlyAdded(18, vr = false) }
  LazyColumn(state = ui.listState("home"), contentPadding = PaddingValues(bottom = 28.dp)) {
    item { PageTitle("首页", "${lib.library.works.size} 部") }
    val resume = ui.resume.value
    if (resume.isNotEmpty()) {
      item { SectionTitle("继续观看") }
      item {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
          items(resume, key = { it.work.key }) { e ->
            WorkCard(lib, e.work, Modifier.width(280.dp), progress = e.progress.toFloat(), note = "还剩 ${minutes(e.remainingMs)}")
          }
        }
      }
    }
    if (vrRecent.isNotEmpty()) {
      item { SectionTitle("最近加入的 VR") }
      item {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
          items(vrRecent, key = { it.key }) { w -> WorkCard(lib, w, Modifier.width(280.dp)) }
        }
      }
    }
    if (flatRecent.isNotEmpty()) {
      item { SectionTitle("最近加入的普通片") }
      item {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
          items(flatRecent, key = { it.key }) { w -> WorkCard(lib, w, Modifier.width(280.dp)) }
        }
      }
    }
  }
}

// ── VR / 全部 ──────────────────────────────────────────────

@Composable
private fun GridPage(lib: LibraryController, title: String, vrOnly: Boolean) {
  val ui = lib.ui
  val works = remember(ui.generation.value, ui.sort.value, ui.filter.value, vrOnly) { lib.gridWorks(vrOnly) }
  Column(Modifier.fillMaxSize()) {
    PageTitle(title, "${works.size} 部")
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(bottom = 14.dp)) {
      // 换了排序、筛选就回到顶上
      WorkSort.entries.forEach { s -> Chip(s.label, ui.sort.value == s) { ui.sort.value = s; ui.resetScroll() } }
      Spacer(Modifier.width(18.dp))
      WorkFilter.entries.forEach { f -> Chip(f.label, ui.filter.value == f) { ui.filter.value = f; ui.resetScroll() } }
      Spacer(Modifier.weight(1f))
      Text("每行", color = Muted, fontSize = 17.sp, modifier = Modifier.padding(end = 6.dp))
      listOf(3, 4, 5).forEach { n -> Chip("$n", ui.columns.value == n) { ui.columns.value = n } }
    }
    WorkGrid(lib, works, ui.columns.value, ui.gridState(if (vrOnly) "vr" else "all"))
  }
}

@Composable
private fun WorkGrid(
    lib: LibraryController,
    works: List<Work>,
    columns: Int,
    state: LazyGridState,
    modifier: Modifier = Modifier,
) {
  if (works.isEmpty()) {
    Text("没有作品", color = Muted, fontSize = 20.sp, modifier = Modifier.padding(top = 40.dp))
    return
  }
  Row(modifier.fillMaxSize()) {
    LazyVerticalGrid(
        columns = GridCells.Fixed(columns),
        state = state,
        modifier = Modifier.weight(1f).fillMaxHeight(),
        horizontalArrangement = Arrangement.spacedBy(18.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
        contentPadding = PaddingValues(bottom = 28.dp),
    ) {
      items(works, key = { it.key }) { w -> WorkCard(lib, w, Modifier.fillMaxWidth()) }
    }
    GridScrollbar(state, columns)
  }
}

/**
 * 网格右边的拖动条：按住扳机拖滑块（或直接点轨道上某处）跳到那里。几百部片用摇杆或拖列表要滚很久（10-30 实测后用户要的）。
 * 按下就跳、不等拖动阈值：射线手抖，等阈值的话短距离拖不动。滑块中心跟着射线走，不按「拖了多少」累加，
 * 这样射线滑出轨道再回来也不会错位。
 * 判定区 48 dp 宽（Meta 规范的最小可点尺寸），画出来的条细一些。全部放得下时不画，但位置留着，免得网格宽度跳。
 */
@Composable
private fun GridScrollbar(state: LazyGridState, columns: Int) {
  val scope = rememberCoroutineScope()
  var trackPx by remember { mutableStateOf(0) }
  var dragging by remember { mutableStateOf(false) }
  // 按行算：滚动位置、可见范围都以行为单位，列数变了也对
  val metrics by remember(state, columns) {
    derivedStateOf {
      val info = state.layoutInfo
      val totalRows = (info.totalItemsCount + columns - 1) / columns
      val visible = info.visibleItemsInfo
      if (totalRows == 0 || visible.isEmpty()) return@derivedStateOf null
      val rowPx = (visible.first().size.height + info.mainAxisItemSpacing).coerceAtLeast(1)
      val viewportRows = (info.viewportEndOffset - info.viewportStartOffset).toFloat() / rowPx
      if (viewportRows >= totalRows) return@derivedStateOf null
      val firstRow = state.firstVisibleItemIndex / columns + state.firstVisibleItemScrollOffset.toFloat() / rowPx
      val maxRow = (totalRows - viewportRows).coerceAtLeast(0.001f)
      ScrollMetrics(
          fraction = (firstRow / maxRow).coerceIn(0f, 1f),
          thumb = (viewportRows / totalRows).coerceIn(0.06f, 1f),
          maxRow = maxRow,
      )
    }
  }
  val m = metrics
  Box(
      Modifier.width(48.dp)
          .fillMaxHeight()
          .padding(bottom = 28.dp)
          .onSizeChanged { trackPx = it.height }
          .pointerInput(state, columns) {
            fun jump(y: Float) {
              val cur = metrics ?: return
              val thumbPx = trackPx * cur.thumb
              val f = ((y - thumbPx / 2) / (trackPx - thumbPx).coerceAtLeast(1f)).coerceIn(0f, 1f)
              val row = (f * cur.maxRow).toInt()
              // 新的一次会顶掉还没滚完的上一次（scrollToItem 抢同一把滚动锁）
              scope.launch { state.scrollToItem(row * columns) }
            }
            awaitEachGesture {
              val down = awaitFirstDown()
              if (metrics == null) return@awaitEachGesture
              dragging = true
              down.consume()
              jump(down.position.y)
              while (true) {
                val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) break
                change.consume()
                jump(change.position.y)
              }
              dragging = false
            }
          },
  ) {
    if (m != null && trackPx > 0) {
      val density = LocalDensity.current
      val trackDp = with(density) { trackPx.toDp() }
      val thumbDp = trackDp * m.thumb
      Box(Modifier.align(Alignment.TopCenter).width(6.dp).fillMaxHeight().clip(CircleShape).background(Line))
      Box(
          Modifier.align(Alignment.TopCenter)
              .offset(y = (trackDp - thumbDp) * m.fraction)
              .width(if (dragging) 18.dp else 12.dp)
              .height(thumbDp)
              .clip(CircleShape)
              .background(if (dragging) Accent else Muted),
      )
    }
  }
}

private class ScrollMetrics(val fraction: Float, val thumb: Float, val maxRow: Float)

/**
 * 作品卡片：横版封面、番号（大）、第一位演员；封面上角标（VR、多段、中字、4K、看过）、底部看到哪的进度条。
 * 封面统一 3:2：JavSP 刮的 fanart 大多是这个比例，裁掉的很少。
 */
@Composable
private fun WorkCard(
    lib: LibraryController,
    work: Work,
    modifier: Modifier,
    progress: Float? = null,
    note: String? = null,
) {
  val api = lib.api
  Column(modifier.clip(RoundedCornerShape(14.dp)).clickable { lib.push(LibPage.Detail(work)) }) {
    Box(Modifier.fillMaxWidth().aspectRatio(1.5f).clip(RoundedCornerShape(12.dp))) {
      EmbyImage(api?.backdropUrl(work.item, EmbyImages.POSTER_WIDTH), Modifier.fillMaxSize())
      Row(Modifier.align(Alignment.TopStart).padding(8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (work.isVr) Badge("VR")
        if (work.isMultiPart) Badge("${work.item.childCount ?: ""} 段".trim())
        if (work.hasChineseSub) Badge("中字")
        if (work.is4K) Badge("4K")
      }
      if (work.watched) Badge("看过", Modifier.align(Alignment.TopEnd).padding(8.dp))
      val p = progress ?: if (work.inProgress) work.progress.toFloat() else null
      if (p != null && p > 0f) {
        Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(5.dp).background(Color(0x66000000)))
        Box(
            Modifier.align(Alignment.BottomStart).fillMaxWidth(p.coerceIn(0f, 1f)).height(5.dp).background(Accent))
      }
    }
    Text(
        work.code,
        color = Ink,
        fontSize = 21.sp,
        fontWeight = FontWeight.Bold,
        maxLines = 1,
        modifier = Modifier.padding(top = 8.dp, start = 2.dp),
    )
    Text(
        note ?: work.actors.firstOrNull() ?: work.title ?: "",
        color = Muted,
        fontSize = 17.sp,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier.padding(start = 2.dp, bottom = 4.dp),
    )
  }
}

/** 封面上的角标：固定半透明黑底白字，压在任何封面上都看得清（和 EmbyJav 一样）。 */
@Composable
private fun Badge(text: String, modifier: Modifier = Modifier) {
  Text(
      text,
      color = Color.White,
      fontSize = 14.sp,
      fontWeight = FontWeight.SemiBold,
      modifier = modifier.background(Color(0xB3000000), RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 3.dp),
  )
}

// ── 演员 ───────────────────────────────────────────────────

@Composable
private fun ActorsPage(lib: LibraryController) {
  val ui = lib.ui
  val actors = remember(ui.generation.value) { lib.library.actorStats() }
  Column(Modifier.fillMaxSize()) {
    PageTitle("演员", "${actors.size} 位")
    val state = ui.gridState("actors")
    Row(Modifier.fillMaxSize()) {
      LazyVerticalGrid(
          columns = GridCells.Fixed(6),
          state = state,
          modifier = Modifier.weight(1f).fillMaxHeight(),
          horizontalArrangement = Arrangement.spacedBy(14.dp),
          verticalArrangement = Arrangement.spacedBy(18.dp),
          contentPadding = PaddingValues(bottom = 28.dp),
      ) {
        items(actors, key = { it.name }) { a ->
          Column(
              Modifier.clip(RoundedCornerShape(14.dp)).clickable { lib.push(LibPage.Actor(a.name)) }.padding(6.dp),
              horizontalAlignment = Alignment.CenterHorizontally,
          ) {
            Avatar(lib, a, 112)
            Text(
                a.name,
                color = Ink,
                fontSize = 18.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(top = 8.dp),
            )
            Text("${a.works} 部", color = Muted, fontSize = 15.sp)
          }
        }
      }
      GridScrollbar(state, 6)
    }
  }
}

@Composable
private fun Avatar(lib: LibraryController, a: ActorStat, sizeDp: Int) {
  val url = lib.api?.personImageUrl(a.person, EmbyImages.AVATAR_WIDTH)
  Box(Modifier.size(sizeDp.dp).clip(CircleShape).background(CellBg), contentAlignment = Alignment.Center) {
    if (url != null) EmbyImage(url, Modifier.fillMaxSize())
    else Text(a.name.take(1), color = Muted, fontSize = (sizeDp / 3).sp)
  }
}

@Composable
private fun ActorPage(lib: LibraryController, name: String) {
  val ui = lib.ui
  val works = remember(ui.generation.value, name) { lib.library.worksOf(name) }
  val stat = remember(ui.generation.value, name) { lib.library.actorStats().find { it.name == name } }
  Column(Modifier.fillMaxSize()) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(bottom = 18.dp)) {
      if (stat != null) Avatar(lib, stat, 96)
      Column(Modifier.padding(start = 20.dp)) {
        Text(name, color = Ink, fontSize = 32.sp, fontWeight = FontWeight.Bold)
        Text(
            "${works.size} 部" + (stat?.let { "  ·  看过 ${it.watched}  ·  VR ${it.vr}" } ?: ""),
            color = Muted,
            fontSize = 18.sp,
        )
      }
    }
    WorkGrid(lib, works, 4, ui.gridState("actor:$name"))
  }
}

// ── 搜索 ───────────────────────────────────────────────────

/**
 * 搜索：番号用专用小键盘（字母 + 数字 + 片库里最常见的前缀），边按边出结果——在头显里用系统键盘打番号太慢；
 * 演员名、标题用下面的输入框（系统键盘）。两边是同一个搜索词，规则和 EmbyJav 一样（Work.matches）。
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SearchPage(lib: LibraryController) {
  val ui = lib.ui
  val query = ui.query.value
  val results = remember(ui.generation.value, query) { if (query.isBlank()) emptyList() else lib.library.search(query) }
  Row(Modifier.fillMaxSize()) {
    Column(Modifier.width(430.dp).fillMaxHeight().verticalScroll(rememberScrollState())) {
      PageTitle("搜索", if (query.isBlank()) "" else "${results.size} 部")
      Row(
          Modifier.fillMaxWidth().height(64.dp).background(CellBg, RoundedCornerShape(14.dp)).padding(horizontal = 18.dp),
          verticalAlignment = Alignment.CenterVertically,
      ) {
        Text(
            query.ifEmpty { "按下面的键输番号" },
            color = if (query.isEmpty()) Dim else Ink,
            fontSize = if (query.isEmpty()) 19.sp else 28.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (query.isNotEmpty()) {
          Text("清空", color = Muted, fontSize = 18.sp, modifier = Modifier.clickable { lib.clearQuery() }.padding(10.dp))
        }
      }
      if (ui.prefixes.value.isNotEmpty()) {
        Text("常见前缀", color = Muted, fontSize = 16.sp, modifier = Modifier.padding(top = 14.dp, bottom = 6.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          ui.prefixes.value.forEach { p -> Key(p, wide = true) { ui.query.value = "$p-" } }
        }
      }
      Spacer(Modifier.height(14.dp))
      FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ('A'..'Z').forEach { c -> Key("$c") { lib.type("$c") } }
      }
      Spacer(Modifier.height(10.dp))
      FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ('0'..'9').forEach { c -> Key("$c") { lib.type("$c") } }
        Key("-") { lib.type("-") }
        Key("⌫", wide = true) { lib.backspace() }
      }
      Text("演员名、标题", color = Muted, fontSize = 16.sp, modifier = Modifier.padding(top = 18.dp, bottom = 6.dp))
      OutlinedTextField(
          value = query,
          onValueChange = { ui.query.value = it },
          singleLine = true,
          placeholder = { Text("点这里用系统键盘输入", color = Dim, fontSize = 18.sp) },
          textStyle = androidx.compose.ui.text.TextStyle(color = Ink, fontSize = 20.sp),
          keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
          colors = fieldColors(),
          modifier = Modifier.fillMaxWidth(),
      )
      Spacer(Modifier.height(24.dp))
    }
    Spacer(Modifier.width(26.dp))
    Box(Modifier.weight(1f).fillMaxHeight().padding(top = 70.dp)) {
      if (query.isNotBlank()) WorkGrid(lib, results, 3, ui.gridState("search:$query"))
    }
  }
}

/** 小键盘上的一个键：至少 52 dp，射线好点中。 */
@Composable
private fun Key(label: String, wide: Boolean = false, onClick: () -> Unit) {
  Box(
      Modifier.height(54.dp)
          .then(if (wide) Modifier.padding(horizontal = 0.dp) else Modifier.width(54.dp))
          .clip(RoundedCornerShape(12.dp))
          .background(CellBg)
          .clickable(onClick = onClick)
          .padding(horizontal = if (wide) 16.dp else 0.dp),
      contentAlignment = Alignment.Center,
  ) {
    Text(label, color = Ink, fontSize = 21.sp, fontWeight = FontWeight.SemiBold)
  }
}

// ── 详情 ───────────────────────────────────────────────────

private val dateFormat = DateTimeFormatter.ofPattern("yyyy-MM-dd").withZone(ZoneId.systemDefault())

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DetailPage(lib: LibraryController, work: Work) {
  val ui = lib.ui
  val segs = ui.segments.value
  val api = lib.api
  Row(Modifier.fillMaxSize().padding(bottom = 24.dp)) {
    // 左：大封面 + 播放按钮
    Column(Modifier.width(500.dp).fillMaxHeight()) {
      Box(Modifier.fillMaxWidth().aspectRatio(1.5f).clip(RoundedCornerShape(16.dp))) {
        EmbyImage(api?.backdropUrl(work.item, EmbyImages.BACKDROP_WIDTH), Modifier.fillMaxSize())
        Box(
            Modifier.fillMaxSize()
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Transparent, Color(0x88000000)))))
      }
      Spacer(Modifier.height(20.dp))
      if (segs == null) {
        Text("读取进度…", color = Muted, fontSize = 18.sp)
      } else if (segs.isEmpty()) {
        Text("这部片没有可以播的分段", color = Muted, fontSize = 18.sp)
      } else {
        val (index, ms) = Library.resumeTarget(segs)
        val resumable = index > 0 || ms > 0
        val label =
            if (!resumable) "播放"
            else "继续播放" + (if (segs.size > 1) " · 第 ${index + 1} 段" else "") + (if (ms > 0) " ${clockText(ms)}" else "")
        BigButton(label, primary = true) { lib.play(work, fromStart = false) }
        if (resumable) {
          Spacer(Modifier.height(12.dp))
          BigButton("从头播放", primary = false) { lib.play(work, fromStart = true) }
        }
        if (ui.playingTitle.value.isNotEmpty()) {
          Text(
              "正在播 ${ui.playingTitle.value}，开始这部会停掉它（进度照常存进 Emby）",
              color = Dim,
              fontSize = 15.sp,
              modifier = Modifier.padding(top = 10.dp),
          )
        }
      }
    }
    Spacer(Modifier.width(30.dp))
    // 右：番号、标题、资料、演员、版本、分段
    LazyColumn(Modifier.weight(1f).fillMaxHeight()) {
      item {
        Text(work.code, color = Ink, fontSize = 44.sp, fontWeight = FontWeight.Bold)
        work.title?.let {
          Text(it, color = Ink, fontSize = 20.sp, lineHeight = 28.sp, maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.height(14.dp))
        val facts =
            listOfNotNull(
                work.releaseDate?.let { "发行 ${dateFormat.format(it)}" },
                // 多段片的条目是剧集，自己没有时长：分段读到后按各段加起来
                (segs?.takeIf { it.size > 1 }?.sumOf { it.runTimeMs } ?: work.runTimeMs)
                    .takeIf { it > 0 }
                    ?.let { "时长 ${minutes(it)}" },
                work.studios.firstOrNull(),
                if (work.isVr) "VR" else null,
            )
        Text(facts.joinToString("  ·  "), color = Muted, fontSize = 18.sp)
      }
      if (work.cast.isNotEmpty()) {
        item { SectionTitle("演员") }
        item {
          FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            work.cast.forEach { p ->
              val stat = lib.library.actorStats().find { it.name == p.name }
              Row(
                  Modifier.clip(RoundedCornerShape(40.dp))
                      .background(CellBg)
                      .clickable { lib.push(LibPage.Actor(p.name)) }
                      .padding(end = 18.dp),
                  verticalAlignment = Alignment.CenterVertically,
              ) {
                if (stat != null) Avatar(lib, stat, 52)
                Text(p.name, color = Ink, fontSize = 18.sp, modifier = Modifier.padding(start = 10.dp))
              }
            }
          }
        }
      }
      if (work.versions.size > 1) {
        item { SectionTitle("版本") }
        item {
          FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            work.versions.forEachIndexed { i, v ->
              Chip(v.label, ui.versionIndex.value == i) { lib.selectVersion(work, i) }
            }
          }
        }
      }
      if (segs != null && segs.size > 1) {
        item { SectionTitle("分段（点哪段从哪段开始）") }
        itemsIndexed(segs) { i, s -> SegmentRow(i, s) { lib.play(work, fromStart = false, segmentIndex = i) } }
      }
      if (work.tags.isNotEmpty()) {
        item { SectionTitle("标签") }
        item { Text(work.tags.joinToString("  ·  "), color = Muted, fontSize = 17.sp, lineHeight = 26.sp) }
      }
    }
  }
}

@Composable
private fun SegmentRow(index: Int, s: EmbyItem, onClick: () -> Unit) {
  val total = s.runTimeMs
  val p = if (s.played) 1f else if (total > 0) (s.resumePositionMs.toFloat() / total).coerceIn(0f, 1f) else 0f
  Row(
      Modifier.fillMaxWidth()
          .padding(vertical = 4.dp)
          .clip(RoundedCornerShape(12.dp))
          .background(CellBg)
          .clickable(onClick = onClick)
          .padding(horizontal = 18.dp, vertical = 14.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    Text("第 ${s.indexNumber ?: (index + 1)} 段", color = Ink, fontSize = 19.sp, modifier = Modifier.width(110.dp))
    Box(Modifier.weight(1f).height(5.dp).background(Color(0x33FFFFFF), RoundedCornerShape(3.dp))) {
      Box(Modifier.fillMaxWidth(p).height(5.dp).background(Accent, RoundedCornerShape(3.dp)))
    }
    Text(
        when {
          s.played -> "看过"
          s.positionTicks > 0 -> clockText(s.resumePositionMs)
          else -> minutes(total)
        },
        color = Muted,
        fontSize = 17.sp,
        textAlign = TextAlign.End,
        modifier = Modifier.width(110.dp),
    )
  }
}

// ── 登录 ───────────────────────────────────────────────────

/**
 * 登录（用户 2026-10-30 定：头显里自己登录）：地址、用户名、密码用系统键盘输；最近用过的地址点一下就填上。
 * 只换地址时密码可以不填（沿用存着的令牌），不存密码。
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LoginPage(lib: LibraryController) {
  val ui = lib.ui
  Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
    Column(Modifier.width(620.dp).verticalScroll(rememberScrollState())) {
      Text("EmbyJav VR", color = Accent, fontSize = 34.sp, fontWeight = FontWeight.Bold)
      Text("登录 Emby", color = Ink, fontSize = 22.sp, modifier = Modifier.padding(top = 4.dp, bottom = 24.dp))
      FieldLabel("服务器地址")
      OutlinedTextField(
          value = ui.server.value,
          onValueChange = { ui.server.value = it },
          singleLine = true,
          textStyle = androidx.compose.ui.text.TextStyle(color = Ink, fontSize = 21.sp),
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next),
          colors = fieldColors(),
          modifier = Modifier.fillMaxWidth(),
      )
      if (ui.recentServers.value.isNotEmpty()) {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.padding(top = 10.dp),
        ) {
          ui.recentServers.value.forEach { s -> Chip(s, ui.server.value == s) { ui.server.value = s } }
        }
      }
      FieldLabel("用户名")
      OutlinedTextField(
          value = ui.user.value,
          onValueChange = { ui.user.value = it },
          singleLine = true,
          textStyle = androidx.compose.ui.text.TextStyle(color = Ink, fontSize = 21.sp),
          keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next),
          colors = fieldColors(),
          modifier = Modifier.fillMaxWidth(),
      )
      FieldLabel("密码（只换地址时可以不填）")
      OutlinedTextField(
          value = ui.password.value,
          onValueChange = { ui.password.value = it },
          singleLine = true,
          visualTransformation = PasswordVisualTransformation(),
          textStyle = androidx.compose.ui.text.TextStyle(color = Ink, fontSize = 21.sp),
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
          // 键盘上点「完成」就登录，不用再把射线挪到登录按钮上
          keyboardActions = KeyboardActions(onDone = { lib.login() }),
          colors = fieldColors(),
          modifier = Modifier.fillMaxWidth(),
      )
      ui.loginError.value?.let {
        Text(it, color = Color(0xFFE59A8C), fontSize = 18.sp, lineHeight = 26.sp, modifier = Modifier.padding(top = 14.dp))
      }
      Spacer(Modifier.height(24.dp))
      BigButton("登录", primary = true) { lib.login() }
      Text(
          "在家用内网地址，在外面用 Tailscale 地址。",
          color = Dim,
          fontSize = 16.sp,
          modifier = Modifier.padding(top = 14.dp),
      )
    }
  }
}

@Composable
private fun FieldLabel(text: String) {
  Text(text, color = Muted, fontSize = 17.sp, modifier = Modifier.padding(top = 16.dp, bottom = 6.dp))
}

@Composable
private fun fieldColors() =
    TextFieldDefaults.outlinedTextFieldColors(
        textColor = Ink,
        cursorColor = Accent,
        focusedBorderColor = Accent,
        unfocusedBorderColor = Dim,
        backgroundColor = CellBg,
    )

// ── 通用小件 ───────────────────────────────────────────────

@Composable
private fun PageTitle(title: String, sub: String) {
  Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.padding(bottom = 16.dp)) {
    Text(title, color = Ink, fontSize = 34.sp, fontWeight = FontWeight.Bold)
    if (sub.isNotEmpty()) Text(sub, color = Muted, fontSize = 18.sp, modifier = Modifier.padding(start = 14.dp, bottom = 5.dp))
  }
}

@Composable
private fun SectionTitle(text: String) {
  Text(text, color = Ink, fontSize = 23.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 22.dp, bottom = 12.dp))
}

@Composable
private fun Chip(label: String, selected: Boolean, onClick: () -> Unit) {
  Text(
      label,
      color = if (selected) OnAccent else Ink,
      fontSize = 17.sp,
      maxLines = 1,
      modifier =
          Modifier.padding(end = 8.dp)
              .clip(RoundedCornerShape(24.dp))
              .background(if (selected) Accent else CellBg)
              .clickable(onClick = onClick)
              .padding(horizontal = 16.dp, vertical = 11.dp),
  )
}

@Composable
private fun BigButton(label: String, primary: Boolean, onClick: () -> Unit) {
  Box(
      Modifier.fillMaxWidth()
          .height(64.dp)
          .clip(RoundedCornerShape(32.dp))
          .background(if (primary) Accent else CellBg)
          .clickable(onClick = onClick),
      contentAlignment = Alignment.Center,
  ) {
    Text(label, color = if (primary) OnAccent else Ink, fontSize = 21.sp, fontWeight = FontWeight.SemiBold)
  }
}

@Composable
private fun Busy(text: String) {
  Box(Modifier.fillMaxSize().background(Color(0x99000000)), contentAlignment = Alignment.Center) {
    Text(
        text,
        color = Ink,
        fontSize = 22.sp,
        modifier = Modifier.background(CellBg, RoundedCornerShape(20.dp)).padding(horizontal = 30.dp, vertical = 20.dp),
    )
  }
}

@Composable
private fun ErrorBanner(msg: String, onRetry: () -> Unit, onClose: () -> Unit) {
  Box(Modifier.fillMaxSize().background(Color(0x99000000)), contentAlignment = Alignment.Center) {
    Column(
        Modifier.width(620.dp).background(CellBg, RoundedCornerShape(20.dp)).padding(28.dp),
    ) {
      Text("出错了", color = Ink, fontSize = 24.sp, fontWeight = FontWeight.Bold)
      Text(msg, color = Muted, fontSize = 18.sp, lineHeight = 26.sp, modifier = Modifier.padding(vertical = 14.dp))
      Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.weight(1f)) { BigButton("重试", primary = true, onClick = onRetry) }
        Box(Modifier.weight(1f)) { BigButton("关闭", primary = false, onClick = onClose) }
      }
    }
  }
}

private fun minutes(ms: Long): String {
  val m = ms / 60_000
  return if (m >= 60) "${m / 60} 小时 ${m % 60} 分" else "$m 分钟"
}

private fun clockText(ms: Long): String {
  val s = ms / 1000
  return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}
