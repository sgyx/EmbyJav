import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// 封面、头像的磁盘缓存。走 Tailscale 中转时一张封面要一两秒，缓存后翻页不用再等。
///
/// **缓存的键不含服务器地址**：在家用内网地址、在外面用 Tailscale 地址访问的是同一台 Emby，
/// 同一部片、同一位演员的图只存一份，换地址后直接命中。键由条目 ID、图片类型、Emby 的图片 tag、宽度组成；
/// Emby 换了图 tag 就会变，自然取新图，不用另外判断过期。
///
/// 只缓存图片，不缓存片库数据（Emby 是唯一数据源，见 docs/client/structure.md）。
/// 不设上限、不自动清理（用户决定，2026-10-28），设置页可以手动清除。
class EmbyImageCache {
  EmbyImageCache._();
  static final instance = EmbyImageCache._();

  /// 测试时可以指定目录。
  @visibleForTesting
  Directory? directoryOverride;

  Directory? _dir;

  /// 取不到的图（Emby 返回 404、500）记这么久，期间不再请求。
  /// 演员头像是外部网址、NAS 连不上那个网站时，Emby 每次都要等那个网站超时再返回 500，
  /// 不记的话每次打开、每次滚动都重新等一遍，界面上一直是灰色占位（2026-10-28 发现）。
  /// 键里有 Emby 的图片 tag，补了头像 tag 就变了，不受这个记录影响。
  static const failureTtl = Duration(days: 1);

  final HttpClient _http = HttpClient()
    // 和 EmbyClient 一样直连，不走系统代理
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 10);

  Future<Directory> _directory() async {
    final override = directoryOverride;
    if (override != null) return override;
    final dir = _dir ??= Directory(
      '${(await getApplicationCacheDirectory()).path}${Platform.pathSeparator}emby_images',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 图片地址 → 缓存键。认得 `/emby/Items/{id}/Images/{类型}[/{序号}]?tag=…&maxWidth=…`；
  /// 认不出的地址返回 null（不缓存）。
  static String? keyFor(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final seg = uri.pathSegments;
    final i = seg.indexOf('Items');
    if (i < 0 || seg.length < i + 4 || seg[i + 2] != 'Images') return null;
    final id = seg[i + 1];
    final type = seg[i + 3];
    final index = seg.length > i + 4 ? seg[i + 4] : '';
    final q = uri.queryParameters;
    // 没有 tag 的地址无法判断图换没换，不缓存
    final tag = q['tag'];
    if (tag == null || tag.isEmpty) return null;
    String safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
    return [
      safe(id),
      safe(type) + safe(index),
      safe(tag),
      'w${safe(q['maxWidth'] ?? '')}',
    ].join('_');
  }

  /// 读图：先查磁盘，没有再下载并存盘。下载失败抛异常（界面显示占位色块）。
  Future<Uint8List> load(String url, String key) async {
    final file = File(
      '${(await _directory()).path}${Platform.pathSeparator}$key',
    );
    if (await file.exists()) {
      return file.readAsBytes();
    }
    final failed = File('${file.path}.failed');
    if (await failed.exists() &&
        DateTime.now().difference(await failed.lastModified()) < failureTtl) {
      throw HttpException('图片之前取不到，暂不重试', uri: Uri.parse(url));
    }
    final request = await _http.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      // 只记服务器明确回了错误的；连不上（断网、换地址）不记，下次照常重试
      if (response.statusCode >= 400) {
        await failed.writeAsString('${response.statusCode}');
      }
      throw HttpException('图片 ${response.statusCode}', uri: Uri.parse(url));
    }
    if (await failed.exists()) await failed.delete();
    final bytes = await consolidateHttpClientResponseBytes(response);
    if (bytes.isEmpty) throw HttpException('图片为空', uri: Uri.parse(url));
    // 先写临时文件再改名：写到一半被打断时不会留下半张图
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
    return bytes;
  }

  /// 当前缓存占用的字节数。
  Future<int> size() async {
    var total = 0;
    await for (final f in (await _directory()).list()) {
      if (f is File) total += await f.length();
    }
    return total;
  }

  Future<void> clear() async {
    await for (final f in (await _directory()).list()) {
      if (f is File) await f.delete();
    }
    PaintingBinding.instance.imageCache.clear();
  }
}

/// 带磁盘缓存的 Emby 图片。内存缓存也按 [cacheKey] 认同一张图：换了服务器地址，内存里的也能直接用。
class EmbyImageProvider extends ImageProvider<EmbyImageProvider> {
  const EmbyImageProvider(this.url, this.cacheKey);

  /// 地址认不出时退回普通的 [NetworkImage]（不落盘）。
  static ImageProvider of(String url) {
    final key = EmbyImageCache.keyFor(url);
    return key == null ? NetworkImage(url) : EmbyImageProvider(url, key);
  }

  final String url;
  final String cacheKey;

  @override
  Future<EmbyImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    EmbyImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(decode),
    scale: 1,
    debugLabel: cacheKey,
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await EmbyImageCache.instance.load(url, cacheKey);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is EmbyImageProvider && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}
