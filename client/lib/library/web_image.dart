import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'gfriends.dart' show proxyRule;

/// 外网图片（想要清单里库外作品的封面）：走设置里的代理，落盘缓存。
///
/// 全局 HttpOverrides 一律直连（为了 Emby），外网图片在国内直连多半打不开，所以和 Gfriends 一样自己配代理。
/// 缓存键是地址的哈希；这些图不会换，不用判断过期。
class WebImageProvider extends ImageProvider<WebImageProvider> {
  const WebImageProvider(this.url, this.proxy);

  final String url;
  final String proxy;

  @override
  Future<WebImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    WebImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(decode),
    scale: 1,
    debugLabel: url,
  );

  static Directory? _dir;
  static final _clients = <String, HttpClient>{};

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final dir = _dir ??= Directory(
      '${(await getApplicationCacheDirectory()).path}${Platform.pathSeparator}web_images',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}${fnv1a(url)}');
    Uint8List bytes;
    if (await file.exists()) {
      bytes = await file.readAsBytes();
    } else {
      final client = _clients.putIfAbsent(
        proxy,
        () => HttpClient()
          ..findProxy = proxyRule(proxy)
          ..connectionTimeout = const Duration(seconds: 15),
      );
      final response = await (await client.getUrl(Uri.parse(url))).close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw HttpException('图片 ${response.statusCode}', uri: Uri.parse(url));
      }
      bytes = await consolidateHttpClientResponseBytes(response);
      final tmp = File('${file.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is WebImageProvider && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// 64 位 FNV-1a，转十六进制当文件名。String.hashCode 不保证每次运行都一样，不能用。
String fnv1a(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in s.codeUnits) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0');
}
