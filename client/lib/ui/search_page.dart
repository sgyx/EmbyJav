import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// 搜索：番号（忽略大小写、连字符、前导零）、演员、标题、厂牌。
/// 顶部的输入框和一级页面的胶囊搜索框长得一样，点进来像是「同一个框被激活了」。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.services});

  final AppServices services;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();

  String get _text => _controller.text.trim();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pad = pagePadding(context);
    final results = _text.isEmpty
        ? const []
        : widget.services.repo.query(
            WorkQuery(text: _text, sort: WorkSort.releaseDate),
          );
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide(color: t.line),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SubpageBar(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    style: TextStyle(fontSize: 14, color: t.ink),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: '搜索番号、演员、标题',
                      prefixIcon: Icon(Icons.search, size: 18, color: t.muted),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 40,
                      ),
                      suffixIcon: _text.isEmpty
                          ? null
                          : IconButton(
                              icon: Icon(Icons.close, size: 16, color: t.muted),
                              tooltip: '清空',
                              onPressed: () =>
                                  setState(() => _controller.clear()),
                            ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      border: pill,
                      enabledBorder: pill,
                      focusedBorder: pill.copyWith(
                        borderSide: BorderSide(color: t.ink2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (results.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 18, pad, 6),
                child: Text(
                  '${results.length} 部',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: t.muted,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            Expanded(
              child: _text.isEmpty
                  ? const EmptyHint(
                      icon: Icons.search,
                      text: '番号可以不带连字符，比如 ssis001',
                    )
                  : results.isEmpty
                  ? EmptyHint(
                      icon: Icons.search_off,
                      text: '没有找到「$_text」',
                    )
                  : WorkGrid(
                      works: [...results],
                      client: widget.services.client,
                      onOpen: (w) => widget.services.openWork(context, w),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
