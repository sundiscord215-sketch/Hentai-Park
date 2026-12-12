import 'package:flutter/material.dart';

import '../../core/content_scope.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../engine/source_manager.dart';
import '../history/history_page.dart';
import '../jav/actress_cache.dart';
import '../jav/actress_catalog_page.dart';
import '../nav.dart';
import '../rankings/rankings_page.dart';
import '../search/reverse_search_page.dart';
import 'hub_style.dart';

class HubGroup {
  const HubGroup(this.id, this.title, this.icon, this.sources, this.scope);
  final String id;
  final String title;
  final IconData icon;
  final List<String> sources;
  final ContentScope scope;
}

const hubGroups = <HubGroup>[
  HubGroup(
    'doujin',
    '同人志',
    Icons.menu_book_rounded,
    ['doujinlc', 'mikudoujin', 'nekohentai', 'nhentai', 'ehentai'],
    ContentScope.domain(SourceCategory.doujin),
  ),
  HubGroup(
    'jav',
    'JAV',
    Icons.movie_outlined,
    ['missav', 'supjav', 'jable', 'av123'],
    ContentScope.domain(SourceCategory.jav),
  ),
  HubGroup(
    'asmr',
    'ASMR',
    Icons.headphones_rounded,
    [
      'hentaiasmr',
      'asmrhoney',
      'literotica_audio',
      'jasmr',
      'asmrmoon',
      'eroasmr',
    ],
    ContentScope.domain(SourceCategory.asmr),
  ),
  HubGroup(
    'video',
    '视频',
    Icons.play_circle_outline_rounded,
    [
      'alphahen',
      'pornhub',
      'xvideos',
      'xhamster',
      'porn91',
      'spankbang',
      'eporner',
      'thumbzilla',
      'ixxx',
      'tubesafari',
      'rouvideo',
    ],
    ContentScope.all(),
  ),
  HubGroup(
    'image',
    '图片',
    Icons.photo_outlined,
    ['pixiv', 'danbooru', 'ehentai'],
    ContentScope.all(),
  ),
];

/// Custom build: dark/purple home with one numbered card per category.
class HubHome extends StatefulWidget {
  const HubHome({super.key});

  @override
  State<HubHome> createState() => _HubHomeState();
}

class _HubHomeState extends State<HubHome> {
  @override
  void initState() {
    super.initState();
    ActressCache.instance.warm();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: HubStyle.bg,
      child: SafeArea(
        bottom: false,
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const HubTitle('PARK'),
          const SizedBox(height: 6),
          Text(
            tr('选择分类'),
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: HubStyle.purple,
                  shape: const RoundedRectangleBorder(),
                ),
                onPressed: () => Nav.push(context, const HistoryPage()),
                child: Text(tr('继续')),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                  shape: const RoundedRectangleBorder(),
                ),
                onPressed: () => Nav.openAggregateSearch(context),
                child: Text(tr('聚合搜索')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => Nav.push(context, const RankingsPage()),
                icon: const Icon(Icons.leaderboard_outlined, size: 18),
                label: Text(tr('排行')),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: () => Nav.push(context, const ReverseSearchPage()),
                icon: const Icon(Icons.image_search_outlined, size: 18),
                label: Text(tr('搜图')),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.25,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < hubGroups.length; i++)
                HubCard(
                  index: i + 1,
                  icon: hubGroups[i].icon,
                  title: tr(hubGroups[i].title),
                  subtitle: '${hubGroups[i].sources.length}',
                  onTap: () => Nav.push(
                    context,
                    HubGroupPage(group: hubGroups[i]),
                  ),
                ),
              HubCard(
                index: hubGroups.length + 1,
                icon: Icons.history_rounded,
                title: tr('历史'),
                onTap: () => Nav.push(context, const HistoryPage()),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class HubGroupPage extends StatelessWidget {
  const HubGroupPage({super.key, required this.group});
  final HubGroup group;

  Widget _tool(IconData icon, String label, VoidCallback onTap) => Expanded(
    child: InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border.all(color: Colors.white)),
        child: Column(
          children: [
            Icon(icon, color: HubStyle.purple),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sm = SourceManager.instance;
    final sources = [
      for (final key in group.sources)
        if (sm.manifest(key) != null) key,
    ];
    final tools = <Widget>[
      _tool(
        Icons.search_rounded,
        tr('聚合搜索'),
        () => Nav.openAggregateSearch(context, scope: group.scope),
      ),
      if (group.id == 'jav') ...[
        const SizedBox(width: 8),
        _tool(
          Icons.face_retouching_natural_outlined,
          tr('演员'),
          () => Nav.push(context, const ActressCatalogPage()),
        ),
      ],
    ];
    return Scaffold(
      backgroundColor: HubStyle.bg,
      appBar: AppBar(
        backgroundColor: HubStyle.bg,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          HubTitle(tr(group.title).toUpperCase()),
          const SizedBox(height: 16),
          Row(children: tools),
          const SizedBox(height: 20),
          GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.6,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < sources.length; i++)
                HubCard(
                  index: i + 1,
                  icon: group.icon,
                  title: sm.manifest(sources[i])!.name,
                  onTap: () => Nav.openSource(context, sources[i]),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
