import 'package:flutter/material.dart';

import '../library/library_repository.dart';
import 'app_shell.dart';
import 'widgets.dart';

/// 搜索：番号（忽略大小写、连字符、前导零）、演员、标题、厂牌。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.services});

  final AppServices services;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final results = _text.trim().isEmpty
        ? const []
        : widget.services.repo.query(
            WorkQuery(text: _text, sort: WorkSort.releaseDate),
          );
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '番号、演员、标题',
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _text = v),
        ),
      ),
      body: _text.trim().isEmpty
          ? const Center(child: Text('输入番号可以不带连字符，比如 ssis001'))
          : results.isEmpty
          ? const Center(child: Text('没有找到'))
          : WorkGrid(
              works: [...results],
              client: widget.services.client,
              onOpen: (w) => widget.services.openWork(context, w),
            ),
    );
  }
}
