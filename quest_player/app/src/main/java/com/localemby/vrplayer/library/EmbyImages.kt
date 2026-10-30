package com.localemby.vrplayer.library

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Log
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import java.io.File
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URL
import java.util.concurrent.Executors
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext

/**
 * 封面、头像：内存 + 磁盘两级缓存，规则照 EmbyJav 的 `client/lib/emby/image_cache.dart`：
 *
 * - **缓存键不含服务器地址**（内网、Tailscale 是同一台 Emby，存一份）：条目 ID + 图片类型 + Emby 的图片 tag + 宽度。
 *   tag 变了就是换了图，自然取新的，不用另判过期。所以请求的宽度只用固定几档（[POSTER_WIDTH] 这些），不按显示大小算。
 * - 没有 tag 的地址不缓存；服务器明确回了错误（404、500）的记一天不再请求（演员头像是外链时 Emby 每次都要等超时）。
 * - 直连不走代理（CLAUDE.md 硬约束 5）。
 * - 只缓存图片，不缓存片库数据（硬约束 1）。
 *
 * 不用 Coil：多一个依赖 Windows 那台编译时就要多下载一次；要的功能也就这么多。
 */
object EmbyImages {
  /** 固定几档宽度（像素）。卡片在面板上约 280 dp 宽，面板每米 600 dp、贴图按 1.0 倍，480 够清楚。 */
  const val POSTER_WIDTH = 480
  const val BACKDROP_WIDTH = 1280
  const val AVATAR_WIDTH = 240

  private const val FAILURE_TTL_MS = 24 * 3600 * 1000L
  private const val TAG = "EmbyJavVr"

  // 同时最多下 4 张：几十张一起发会把 8K 播放的带宽和 NAS 都挤住
  private val io = Executors.newFixedThreadPool(4).asCoroutineDispatcher()

  // 内存里按字节算，最多 96 MB：一屏十几张卡片来回翻不用再解码
  private val memory =
      object : LruCache<String, Bitmap>(96 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
      }

  private var dir: File? = null

  fun init(context: Context) {
    if (dir == null) dir = File(context.cacheDir, "emby_images").apply { mkdirs() }
  }

  /** 图片地址 → 缓存键，和 EmbyJav 的 `keyFor` 一样；认不出或没有 tag 返回 null（不缓存）。 */
  fun keyFor(url: String): String? {
    val uri = Uri.parse(url)
    val seg = uri.pathSegments
    val i = seg.indexOf("Items")
    if (i < 0 || seg.size < i + 4 || seg[i + 2] != "Images") return null
    val tag = uri.getQueryParameter("tag")
    if (tag.isNullOrEmpty()) return null
    fun safe(s: String) = s.replace(Regex("[^A-Za-z0-9-]"), "")
    val index = if (seg.size > i + 4) seg[i + 4] else ""
    return listOf(
            safe(seg[i + 1]),
            safe(seg[i + 3]) + safe(index),
            safe(tag),
            "w" + safe(uri.getQueryParameter("maxWidth") ?: ""),
        )
        .joinToString("_")
  }

  fun cached(url: String): Bitmap? = keyFor(url)?.let { memory.get(it) }

  /** 读图：内存 → 磁盘 → 下载存盘。取不到返回 null（界面显示占位色块）。 */
  suspend fun load(url: String): Bitmap? =
      withContext(io) {
        val key = keyFor(url)
        key?.let { memory.get(it) }?.let { return@withContext it }
        val bytes = try {
          readOrDownload(url, key)
        } catch (e: Exception) {
          Log.w(TAG, "图片取不到：${e.javaClass.simpleName} ${e.message}")
          null
        } ?: return@withContext null
        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@withContext null
        if (key != null) memory.put(key, bmp)
        bmp
      }

  private fun readOrDownload(url: String, key: String?): ByteArray? {
    val base = dir
    val file = if (key != null && base != null) File(base, key) else null
    if (file != null && file.exists()) return file.readBytes()
    val failed = file?.let { File(it.path + ".failed") }
    if (failed != null && failed.exists() && System.currentTimeMillis() - failed.lastModified() < FAILURE_TTL_MS) {
      return null
    }
    val conn = URL(url).openConnection(Proxy.NO_PROXY) as HttpURLConnection
    conn.connectTimeout = 10_000
    conn.readTimeout = 20_000
    try {
      val code = conn.responseCode
      if (code != 200) {
        // 只记服务器明确回了错误的；连不上（断网、换地址）不记，下次照常重试
        if (code >= 400) failed?.writeText("$code")
        return null
      }
      val bytes = conn.inputStream.use { it.readBytes() }
      if (bytes.isEmpty()) return null
      failed?.delete()
      if (file != null) {
        // 先写临时文件再改名：写到一半被打断时不会留下半张图
        // 目录可能被系统清缓存时删掉了（2026-10-30 模拟器上遇到写不进去），每次写前确认一下
        file.parentFile?.mkdirs()
        val tmp = File(file.path + ".part")
        tmp.writeBytes(bytes)
        tmp.renameTo(file)
      }
      return bytes
    } finally {
      conn.disconnect()
    }
  }
}

/** 一张 Emby 图：先显示占位色块，取到了换成图。[url] 为 null（没有图）时一直是占位。 */
@Composable
fun EmbyImage(
    url: String?,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
    placeholder: Color = Color(0xFF26241F),
) {
  var bitmap by remember(url) { mutableStateOf(url?.let { EmbyImages.cached(it) }) }
  LaunchedEffect(url) {
    if (url != null && bitmap == null) bitmap = EmbyImages.load(url)
  }
  val bmp = bitmap
  if (bmp == null) {
    Box(modifier.background(placeholder))
  } else {
    Image(bmp.asImageBitmap(), contentDescription = null, modifier = modifier, contentScale = contentScale)
  }
}
