import 'package:flutter/material.dart';

import '../../core/content_scope.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../engine/source_manager.dart';
import '../kit/kit.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Custom build: browse actresses (photos from MissAV) and open the aggregate
/// search for her name, so every JAV site shows its own list of her videos.
class ActressCatalogPage extends StatefulWidget {
  const ActressCatalogPage({super.key});

  @override
  State<ActressCatalogPage> createState() => _ActressCatalogPageState();
}

class _ActressCatalogPageState extends State<ActressCatalogPage> {
  static const _source = 'missav';
  static const _feed = 'actresses';
  final _scroll = ScrollController();
  final List<WorkItem> _items = [];
  int _page = 0;
  bool _loading = false;
  bool _more = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients &&
          _scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
    _loadMore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await SourceManager.instance.feed(
        _source,
        _feed,
        page: _page + 1,
      );
      if (!mounted) return;
      setState(() {
        _page += 1;
        final seen = _items.map((e) => e.id).toSet();
        _items.addAll(result.items.where((e) => seen.add(e.id)));
        _more = result.hasNext && result.items.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _open(WorkItem item) {
    final keyword = (item.json['keyword'] as String?)?.trim();
    Nav.openAggregateSearch(
      context,
      keyword: (keyword == null || keyword.isEmpty) ? item.title : keyword,
      scope: const ContentScope.domain(SourceCategory.jav),
    );
  }

  Widget _card(WorkItem item) {
    return InkWell(
      borderRadius: Radii.small,
      onTap: () => _open(item),
      child: Padding(
        padding: const EdgeInsets.all(Gap.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipOval(
                child: CoverImage(
                  source: _source,
                  url: item.cover,
                  fit: BoxFit.cover,
                  title: item.title,
                ),
              ),
            ),
            const SizedBox(height: Gap.xs),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.text.labelMedium,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('演员'))),
      body: Column(
        children: [
          Expanded(
            child: _items.isEmpty && !_loading && _error == null
                ? Center(child: Text(tr('没有内容')))
                : GridView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(Gap.m),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: .72,
                          crossAxisSpacing: Gap.xs,
                          mainAxisSpacing: Gap.xs,
                        ),
                    itemCount: _items.length,
                    itemBuilder: (context, i) => _card(_items[i]),
                  ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(Gap.m),
              child: CircularProgressIndicator(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(Gap.m),
              child: FilledButton.tonal(
                onPressed: _loadMore,
                child: Text(tr('重试')),
              ),
            ),
        ],
      ),
    );
  }
}
