import 'package:flutter/material.dart';

import '../../core/content_scope.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../hub/hub_style.dart';
import '../nav.dart';
import '../widgets/common.dart';
import 'actress_cache.dart';
import 'actress_stars.dart';

/// Custom build: browse actresses (photos from MissAV), search by name, star
/// favourites, and open the aggregate JAV search for her name.
class ActressCatalogPage extends StatefulWidget {
  const ActressCatalogPage({super.key});

  @override
  State<ActressCatalogPage> createState() => _ActressCatalogPageState();
}

class _Entry {
  _Entry(this.keyword, this.title, this.cover, [this.subtitle = '']);
  final String keyword;
  final String title;
  final String cover;
  final String subtitle;
}

class _ActressCatalogPageState extends State<ActressCatalogPage> {
  static const _source = 'missav';
  static const _feed = 'actresses';
  final _scroll = ScrollController();
  final _query = TextEditingController();
  final List<_Entry> _items = [];
  int _page = 0;
  bool _loading = false;
  bool _more = true;
  bool _starredOnly = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    ActressStars.instance.load();
    ActressStars.instance.addListener(_stars);
    _scroll.addListener(() {
      if (_scroll.hasClients &&
          _scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
    _init();
  }

  Future<void> _init() async {
    final cache = ActressCache.instance;
    await cache.load();
    if (!mounted) return;
    if (cache.items.isNotEmpty) {
      setState(() {
        for (final m in cache.items) {
          _items.add(
            _Entry(
              m['keyword'] ?? '',
              m['title'] ?? '',
              m['cover'] ?? '',
              m['subtitle'] ?? '',
            ),
          );
        }
        _page = cache.pages;
      });
      cache.page(_page + 1).then((_) {}, onError: (Object _) {});
    } else {
      await _loadMore();
    }
  }

  void _stars() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ActressStars.instance.removeListener(_stars);
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ActressCache.instance.page(_page + 1);
      if (!mounted) return;
      setState(() {
        _page += 1;
        final seen = _items.map((e) => e.keyword).toSet();
        for (final item in result.items) {
          final raw = (item.json['keyword'] as String?)?.trim();
          final keyword = (raw == null || raw.isEmpty) ? item.title : raw;
          if (seen.add(keyword)) {
            _items.add(_Entry(keyword, item.title, item.cover, item.subtitle));
          }
        }
        _more = result.hasNext && result.items.isNotEmpty;
        _loading = false;
      });
      ActressCache.instance.remember([
        for (final e in _items)
          {
            'keyword': e.keyword,
            'title': e.title,
            'cover': e.cover,
            'subtitle': e.subtitle,
          },
      ], _page);
      if (_more) {
        ActressCache.instance.page(_page + 1).then((_) {}, onError: (Object _) {});
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _open(String keyword) {
    Nav.openAggregateSearch(
      context,
      keyword: keyword,
      scope: const ContentScope.domain(SourceCategory.jav),
    );
  }

  List<_Entry> _visible() {
    final stars = ActressStars.instance;
    final q = _query.text.trim().toLowerCase();
    Iterable<_Entry> list = _items;
    if (_starredOnly) {
      list = [
        for (final s in stars.items)
          _Entry(
            s['keyword'] ?? '',
            s['title'] ?? '',
            s['cover'] ?? '',
            s['subtitle'] ?? '',
          ),
      ];
    }
    if (q.isNotEmpty) {
      list = list.where(
        (e) =>
            e.title.toLowerCase().contains(q) ||
            e.subtitle.toLowerCase().contains(q) ||
            e.keyword.toLowerCase().contains(q),
      );
    }
    final out = list.toList();
    if (!_starredOnly) {
      out.sort((a, b) {
        final sa = stars.has(a.keyword) ? 0 : 1;
        final sb = stars.has(b.keyword) ? 0 : 1;
        return sa.compareTo(sb);
      });
    }
    return out;
  }

  Widget _card(_Entry e) {
    final starred = ActressStars.instance.has(e.keyword);
    return InkWell(
      onTap: () => _open(e.keyword),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipOval(
                    child: CoverImage(
                      source: _source,
                      url: e.cover,
                      fit: BoxFit.cover,
                      title: e.title,
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => ActressStars.instance.toggle(
                      keyword: e.keyword,
                      title: e.title,
                      cover: e.cover,
                      subtitle: e.subtitle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        starred ? Icons.star_rounded : Icons.star_border_rounded,
                        size: 24,
                        color: starred ? HubStyle.purple : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              e.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
            if (e.subtitle.isNotEmpty)
              Text(
                e.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tab(String label, bool on, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on ? HubStyle.purple : null,
          border: Border.all(color: on ? HubStyle.purple : Colors.white38),
        ),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final list = _visible();
    final q = _query.text.trim();
    return Scaffold(
      backgroundColor: HubStyle.bg,
      appBar: AppBar(
        backgroundColor: HubStyle.bg,
        foregroundColor: Colors.white,
        title: Text(tr('演员')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _query,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: tr('搜索名字（日文 / 中文 / English）'),
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search, color: Colors.white70),
                enabledBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: Colors.white38),
                ),
                focusedBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: HubStyle.purple),
                ),
                isDense: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                _tab(tr('全部'), !_starredOnly, () {
                  setState(() => _starredOnly = false);
                }),
                _tab(
                  '★ ${tr('收藏')} (${ActressStars.instance.items.length})',
                  _starredOnly,
                  () => setState(() => _starredOnly = true),
                ),
              ],
            ),
          ),
          if (q.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: InkWell(
                onTap: () => _open(q),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: HubStyle.purple),
                  ),
                  child: Text(
                    '${tr('用此名字聚合搜索')}: "$q"',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          Expanded(
            child: list.isEmpty && !_loading
                ? Center(
                    child: Text(
                      tr('没有内容'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  )
                : GridView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: .66,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                    itemCount: list.length,
                    itemBuilder: (context, i) => _card(list[i]),
                  ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(color: HubStyle.purple),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: HubStyle.purple,
                ),
                onPressed: _loadMore,
                child: Text(tr('重试')),
              ),
            ),
        ],
      ),
    );
  }
}
