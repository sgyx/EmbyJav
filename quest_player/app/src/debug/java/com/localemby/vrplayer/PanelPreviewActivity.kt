package com.localemby.vrplayer

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.localemby.vrplayer.library.LIBRARY_HEIGHT_DP
import com.localemby.vrplayer.library.LIBRARY_WIDTH_DP
import com.localemby.vrplayer.library.LibraryController
import com.localemby.vrplayer.library.LibraryPanel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/**
 * 只在调试包里：在普通安卓模拟器的平面窗口里显示片库面板，按面板的 dp 大小画（窗口小时缩放看全）。
 * 选片后不播放（模拟器跑不了沉浸画面），只打日志。用法见 docs/client/quest_vr_app.md「在 Mac 上看片库面板」。
 *
 *     adb shell am start -n com.localemby.vrplayer/.PanelPreviewActivity
 */
class PanelPreviewActivity : ComponentActivity() {
  private val scope = CoroutineScope(Dispatchers.Main)

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val library =
        LibraryController(this, scope) { req ->
          Log.i("EmbyJavVr", "预览：要播 ${req.title}，${req.segments.size} 段，从第 ${req.startIndex + 1} 段 ${req.startTicks / 10_000_000} 秒")
        }
    library.start()
    // 模拟器的返回键当头显的 B 键：退一层页
    onBackPressedDispatcher.addCallback(
        this,
        object : androidx.activity.OnBackPressedCallback(true) {
          override fun handleOnBackPressed() {
            if (!library.back()) finish()
          }
        })
    setContent {
      Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) {
        Box(Modifier.requiredSize(LIBRARY_WIDTH_DP.dp, LIBRARY_HEIGHT_DP.dp)) { LibraryPanel(library) }
      }
    }
  }
}
