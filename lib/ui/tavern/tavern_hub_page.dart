import 'package:flutter/material.dart';

import '../../core/content_scope.dart';
import '../../core/models.dart';
import '../../engine/source_manager.dart';
import '../kit/kit.dart';
import '../nav.dart';
import '../theme.dart';
import 'tavern_domain_notice.dart';

/// Tavern entry for the NSFW area: create / import / manage tools plus the card sites.
class TavernHubPage extends StatelessWidget {
  const TavernHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    final sm = SourceManager.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Tavern')),
      body: ListenableBuilder(
        listenable: sm,
        builder: (context, _) {
          final keys = [
            for (final source in sm.enabled)
              if (source.manifest!.category == SourceCategory.tavern)
                source.manifest!.key,
          ];
          return ListView(
            children: [
              const TavernDomainNotice(),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.l,
                  Gap.page,
                  Gap.s,
                ),
                child: Text('เว็บการ์ดตัวละคร', style: context.text.titleMedium),
              ),
              for (final key in keys)
                ListTile(
                  leading: const Icon(Icons.public_rounded),
                  title: Text(sm.manifest(key)?.name ?? key),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Nav.openSource(context, key),
                ),
              ListTile(
                leading: const Icon(Icons.search_rounded),
                title: const Text('ค้นหาใน Tavern'),
                onTap: () => Nav.openAggregateSearch(
                  context,
                  scope: ContentScope.domain(SourceCategory.tavern),
                ),
              ),
              const SizedBox(height: Gap.xl),
            ],
          );
        },
      ),
    );
  }
}
