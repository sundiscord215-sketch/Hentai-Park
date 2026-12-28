import '../home/home_page.dart';
import 'package:flutter/material.dart';

import '../../core/content_scope.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/section.dart';
import '../../engine/source_manager.dart';
import '../history/history_page.dart';
import '../jav/actress_cache.dart';
import '../jav/actress_catalog_page.dart';
import '../library/downloads_page.dart';
import '../library/library_page.dart';
import '../nav.dart';
import '../theme.dart';
import 'hub_style.dart';
import 'section_tabs.dart';
import 'standalone_page.dart';
import 'taimanin_page.dart';
import '../tavern/tavern_hub_page.dart';

class HubGroup {
  const HubGroup(
    this.id,
    this.title,
    this.icon,
    this.sources,
    this.scope, {
    this.section = Section.nsfw,
  });
  final String id;
  final String title;
  final IconData icon;
  final List<String> sources;
  final ContentScope scope;
  final Section section;
}

const hubGroups = <HubGroup>[
  HubGroup(
    'manga',
    '漫画',
    Icons.auto_stories_outlined,
    ['gomangax', 'upmanga', 'nekopost'],
    ContentScope.all(),
    section: Section.general,
  ),
  HubGroup(
    'anime',
    '动漫',
    Icons.live_tv_outlined,
    ['anifume'],
    ContentScope.all(),
    section: Section.general,
  ),
  HubGroup(
    'movie',
    '电影',
    Icons.movie_filter_outlined,
    ['overmovies'],
    ContentScope.all(),
    section: Section.general,
  ),
  HubGroup(
    'doujin',
    '同人志',
    Icons.menu_book_rounded,
    ['doujinlc', 'mikudoujin', 'nekohentai', 'nhentai', 'ehentai', 'toongod'],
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
      'xvideos',
      'spankbang',
      'eporner',
      'thumbzilla',
      'x',
      'telegram',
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

/// Custom build: dark/purple home with two areas (general / NSFW), a row of
/// shortcuts and one numbered card per category.
class HubHome extends StatefulWidget {
  const HubHome({super.key});

  @override
  State<HubHome> createState() => _HubHomeState();
}

class _HubHomeState extends State<HubHome> {
  late final PageController _pages = PageController(
    initialPage: _pageOf(Sections.current.value),
  );

  static int _pageOf(Section s) => switch (s) {
    Section.general => 0,
    Section.nsfw => 1,
    Section.og => 2,
  };

  @override
  void initState() {
    super.initState();
    ActressCache.instance.startBackground();
    Sections.current.addListener(_follow);
  }

  @override
  void dispose() {
    Sections.current.removeListener(_follow);
    _pages.dispose();
    super.dispose();
  }

  /// A tap on the General / NSFW tab slides the pages instead of jumping.
  void _follow() {
    if (!_pages.hasClients) return;
    final want = _pageOf(Sections.current.value);
    final now = _pages.page ?? want.toDouble();
    if ((now - want).abs() < 0.5) return;
    _pages.animateToPage(
      want,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _shortcut(IconData icon, String label, VoidCallback onTap,
      {bool filled = false}) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: filled ? HubStyle.purple : null,
            border: Border.all(color: filled ? HubStyle.purple : Colors.white),
          ),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionPage(BuildContext context, Section section) {
    final groups = [
      for (final g in hubGroups)
        if (g.section == section) g,
    ];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      key: PageStorageKey('hub-${section.name}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
                Row(
                  children: [
                    _shortcut(
                      Icons.history_rounded,
                      tr('历史'),
                      () => Nav.push(
                        context,
                        const StandalonePage(child: HistoryPage()),
                      ),
                      filled: true,
                    ),
                    const SizedBox(width: 6),
                    _shortcut(
                      Icons.search_rounded,
                      tr('搜索'),
                      () => Nav.openAggregateSearch(context),
                    ),
                    const SizedBox(width: 6),
                    _shortcut(
                      Icons.download_rounded,
                      tr('下载'),
                      () => Nav.push(
                        context,
                        const StandalonePage(
                          child: DownloadsPage(standalone: true),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _shortcut(
                      Icons.star_outline_rounded,
                      tr('收藏'),
                      () => Nav.push(
                        context,
                        const StandalonePage(
                          child: LibraryPage(standalone: true),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.25,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (var i = 0; i < groups.length; i++)
                      HubCard(
                        index: i + 1,
                        icon: groups[i].icon,
                        title: tr(groups[i].title),
                        subtitle: '${groups[i].sources.length}',
                        onTap: () {
                          final sm = SourceManager.instance;
                          final keys = [
                            for (final k in groups[i].sources)
                              if (sm.manifest(k) != null) k,
                          ];
                          if (keys.length == 1) {
                            Nav.openSource(context, keys.first);
                          } else {
                            Nav.push(context, HubGroupPage(group: groups[i]));
                          }
                        },
                      ),
                    if (section == Section.nsfw)
                      HubCard(
                        index: groups.length + 1,
                        icon: Icons.forum_outlined,
                        title: 'Tavern',
                        onTap: () =>
                            Nav.push(context, const TavernHubPage()),
                      ),
                    if (section == Section.nsfw)
                      HubCard(
                        index: groups.length + 2,
                        icon: Icons.auto_stories_outlined,
                        title: 'Taimanin',
                        onTap: () =>
                            Nav.push(context, const TaimaninPage()),
                      ),
                  ],
                ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Swipe left / right to switch between the General and NSFW areas; the pages follow the finger.
    return ColoredBox(
      color: HubStyle.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(alignment: Alignment.centerLeft, child: HubTitle('PARK')),
            ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SectionTabs(dark: true),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => Sections.current.value =
                    Section.values[i.clamp(0, 2)],
                children: [
                  _sectionPage(context, Section.general),
                  _sectionPage(context, Section.nsfw),
                  const HomePage(og: true),
                ],
              ),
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
