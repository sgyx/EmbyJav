import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Gfriends 头像库（https://github.com/gfriends/gfriends）：按演员日文名找头像。
///
/// 这是程序里唯一访问外网的地方（刮削在导入工具里）。全局的 HttpOverrides 一律直连（为了 Emby），
/// 所以这里自己建 HttpClient、自己配代理；在国内不走代理连不上 GitHub。
class Gfriends {
  Gfriends({
    required this.cacheDir,
    String proxy = '',
    this.base = defaultBase,
    http.Client? client,
  }) : _http = client ?? IOClient(proxiedHttpClient(proxy));

  static const defaultBase =
      'https://raw.githubusercontent.com/gfriends/gfriends/master';

  /// 索引约 6 MB，一周内用缓存。
  static const indexMaxAge = Duration(days: 7);

  final String base;
  final Directory cacheDir;
  final http.Client _http;

  File get _indexCache => File('${cacheDir.path}/gfriends_Filetree.json');

  Future<GfriendsIndex> index() async {
    final cache = _indexCache;
    if (await cache.exists() &&
        DateTime.now().difference(await cache.lastModified()) < indexMaxAge) {
      try {
        return GfriendsIndex.fromTree(
          jsonDecode(await cache.readAsString()) as Map<String, dynamic>,
          base,
        );
      } on FormatException {
        // 上次没下完的半截文件：重新下载
      }
    }
    final res = await _fetch('$base/Filetree.json', const Duration(minutes: 3));
    final tree = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    await cache.parent.create(recursive: true);
    await cache.writeAsBytes(res.bodyBytes);
    return GfriendsIndex.fromTree(tree, base);
  }

  /// 下载一张头像，返回图片字节和类型。
  Future<(List<int>, String)> download(String url) async {
    final res = await _fetch(url, const Duration(seconds: 60));
    var type = res.headers['content-type']?.split(';').first.trim() ?? '';
    if (!type.startsWith('image/')) {
      type = url.toLowerCase().contains('.png') ? 'image/png' : 'image/jpeg';
    }
    return (res.bodyBytes, type);
  }

  Future<http.Response> _fetch(String url, Duration timeout) async {
    try {
      final res = await _http.get(Uri.parse(url)).timeout(timeout);
      if (res.statusCode != 200) {
        throw GfriendsException('GitHub 返回 ${res.statusCode}');
      }
      return res;
    } on TimeoutException {
      throw GfriendsException('连 GitHub 超时，检查一下代理');
    } on SocketException {
      throw GfriendsException('连不上 GitHub，检查一下代理');
    } on http.ClientException {
      throw GfriendsException('连不上 GitHub，检查一下代理');
    } on HandshakeException {
      throw GfriendsException('连不上 GitHub，检查一下代理');
    }
  }

  void close() => _http.close();
}

/// 按设置里的代理建 HttpClient。没填代理时看环境变量（开发时从终端启动有用），都没有就直连。
/// Dart 只支持 HTTP 代理，`socks5://` 用不了。
HttpClient proxiedHttpClient(String proxy) => HttpClient()
  ..connectionTimeout = const Duration(seconds: 15)
  ..findProxy = proxyRule(proxy);

String Function(Uri) proxyRule(String proxy) {
  final p = proxy.trim();
  if (p.isEmpty) return HttpClient.findProxyFromEnvironment;
  final uri = Uri.tryParse(p.contains('://') ? p : 'http://$p');
  final hostPort = uri == null || uri.host.isEmpty
      ? p
      : '${uri.host}:${uri.hasPort ? uri.port : 80}';
  return (_) => 'PROXY $hostPort';
}

class GfriendsException implements Exception {
  GfriendsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 名字 → 图片地址。
class GfriendsIndex {
  GfriendsIndex(this.byName);

  /// Filetree.json：`{"Content": {厂牌目录: {"名字.jpg": "名字.jpg?t=…"}}}`。
  /// 同一个人在多个厂牌目录里都有时，优先文件名带 AI-Fix 的（放大修复过），其次取目录顺序的第一个。
  /// 这个优先级是推断的，见 docs/QA_PENDING.md。
  factory GfriendsIndex.fromTree(Map<String, dynamic> tree, String base) {
    final index = <String, String>{};
    final content = (tree['Content'] as Map?) ?? const {};
    for (final MapEntry(key: folder, value: files) in content.entries) {
      for (final MapEntry(key: key, value: value) in (files as Map).entries) {
        final file = '$key';
        final dot = file.lastIndexOf('.');
        final name = normName(dot > 0 ? file.substring(0, dot) : file);
        final filename = '$value'.split('?').first;
        final url =
            '$base/Content/${Uri.encodeComponent('$folder')}/${Uri.encodeComponent(filename)}';
        final old = index[name];
        if (old == null ||
            (filename.contains('AI-Fix') && !old.contains('AI-Fix'))) {
          index[name] = url;
        }
      }
    }
    return GfriendsIndex(index);
  }

  final Map<String, String> byName;

  int get length => byName.length;

  String? match(String name) {
    for (final v in nameVariants(name)) {
      final url = byName[v];
      if (url != null) return url;
    }
    return null;
  }
}

/// 全角转半角、去空格。Gfriends 的文件名是日文名，和 JavSP 写进 NFO 的演员名一致；中文译名对不上。
/// （tools/gfriends_avatars.py 用的是 Unicode NFKC；Dart 没有，名字里实际出现的只有全角字母数字括号和全角空格。）
String normName(String name) {
  final out = StringBuffer();
  for (final r in name.runes) {
    if (r >= 0xFF01 && r <= 0xFF5E) {
      out.writeCharCode(r - 0xFEE0);
    } else if (r == 0x3000 || r == 0x20 || r == 0x09 || r == 0x0A) {
      continue;
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

/// 「名前（旧名）」这样带括号的，也试括号外和括号里的名字。
List<String> nameVariants(String name) {
  final n = normName(name);
  final out = <String>[n];
  final open = n.indexOf('(');
  if (open > 0 && n.endsWith(')')) {
    out
      ..add(n.substring(0, open))
      ..add(n.substring(open + 1, n.length - 1));
  }
  return [
    ...{...out}.where((v) => v.isNotEmpty),
  ];
}
