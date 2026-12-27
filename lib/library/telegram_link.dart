import 'dart:io';

import '../engine/source_manager.dart';
import '../subscriptions/models.dart';
import 'shared_import.dart';

/// A t.me post link: channel target id (as the telegram source expects) and message id.
({String target, int message})? parseTelegramPostLink(String text) {
  final m = RegExp(
    r'https?://(?:www\.)?(?:t|telegram)\.me/(?:s/)?(c/\d{1,16}|[A-Za-z][A-Za-z0-9_]{3,31})((?:/\d{1,10})+)',
  ).firstMatch(text);
  if (m == null) return null;
  final ids = m.group(2)!.split('/').where((e) => e.isNotEmpty).toList();
  final message = int.tryParse(ids.last);
  if (message == null || message < 1) return null;
  var chan = m.group(1)!;
  chan = chan.startsWith('c/') ? 'channel:${chan.substring(2)}' : chan;
  return (target: chan, message: message);
}

/// Downloads one Telegram post (all its photos/videos) into the app's downloads.
/// Returns the number of saved files; throws on lookup errors.
Future<int> downloadTelegramPost(
  String target,
  int message, {
  void Function(String)? status,
}) async {
  const key = 'telegram';
  final sources = SourceManager.instance;
  // offset_id is exclusive and newest-first, so ask for a bit above the wanted message
  // to include the rest of an album.
  final page = await sources.subscriptionPosts(
    key,
    target,
    cursor: (message + 10).toString(),
  );
  SubscriptionPost? post;
  for (final item in page.items) {
    final hit =
        item.id == message.toString() ||
        item.media.any((x) {
          final r = x.json['resource'];
          return r is Map && r['messageId'] == message;
        });
    if (hit) {
      post = item;
      break;
    }
  }
  if (post == null || post.media.isEmpty) return 0;
  var saved = 0;
  final label = target.startsWith('channel:') ? target : '@$target';
  for (var i = 0; i < post.media.length; i++) {
    final media = post.media[i];
    status?.call('${i + 1}/${post.media.length}');
    final File file = await sources.subscriptionMediaFile(key, media);
    final ext = media.type == 'video' ? 'mp4' : 'jpg';
    final id = (media.json['id'] ?? message).toString();
    final ok = await importSharedFile(
      file,
      '$label $id.$ext',
      media.type == 'video' ? 'video/mp4' : 'image/jpeg',
      deleteSource: false,
    );
    if (ok) saved++;
  }
  return saved;
}
