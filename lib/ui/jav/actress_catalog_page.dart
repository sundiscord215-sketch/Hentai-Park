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

class _ActressCatalogPageState extends State<ActressCatalogPage> {
  static const _source = 'missav';
  final _query = TextEditingController();
  bool _starredOnly = false;

  @override
  void initState() {
    super.initState();
    ActressStars.instance.load();
    ActressCache.instance.startBackground();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _open(String keyword) {
    Nav.openAggregateSearch(
      context,
      keyword: keyword,
      scope: const ContentScope.domain(SourceCategory.jav),
    );
  }

  List<ActressEntry> _visible() {
    final stars = ActressStars.instance;
    final q = _query.text.trim().toLowerCase();
    if (_starredOnly) {
      return [
        for (final s in stars.items)
          if (q.isEmpty ||
              '${s['title']} ${s['subtitle']} ${s['keyword']}'
                  .toLowerCase()
                  .contains(q))
            ActressEntry(
              keyword: s['keyword'] ?? '',
              title: s['title'] ?? '',
              subtitle: s['subtitle'] ?? '',
              cover: s['cover'] ?? '',
              search: '',
            ),
      ];
    }
    final starred = <ActressEntry>[];
    final rest = <ActressEntry>[];
    for (final e in ActressCache.instance.all) {
      if (q.isNotEmpty && !e.search.contains(q)) continue;
      (stars.has(e.keyword) ? starred : rest).add(e);
    }
    return [...starred, ...rest];
  }

  Widget _card(ActressEntry e) {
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ActressCache.instance, ActressStars.instance]),
    builder: (context, _) => _scaffold(context),
  );

  Widget _scaffold(BuildContext context) {
    final list = _visible();
    final q = _query.text.trim();
    final cache = ActressCache.instance;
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
            child: list.isEmpty
                ? Center(
                    child: Text(
                      tr('没有内容'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  )
                : GridView.builder(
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
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              cache.finished
                  ? '${cache.all.length}'
                  : '${cache.all.length} · ...',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
