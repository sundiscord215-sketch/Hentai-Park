import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/models.dart';
import '../core/storage.dart';
import 'downloads.dart';

const _videoExts = {'mp4', 'webm', 'mov', 'mkv', 'm4v', '3gp'};
const _imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif'};

/// Stores a file shared from another app (for example Telegram) in the app's downloads.
/// Videos become a playable offline video, images a one-page comic. Returns false when the
/// type is not supported. The temporary [source] file is always removed.
Future<bool> importSharedFile(
  File source,
  String name,
  String mime, {
  bool deleteSource = true,
}) async {
  try {
    var ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (!_videoExts.contains(ext) && !_imageExts.contains(ext)) {
      final m = mime.toLowerCase();
      ext = m.startsWith('video/')
          ? (m.contains('webm') ? 'webm' : 'mp4')
          : m.contains('png')
          ? 'png'
          : m.contains('webp')
          ? 'webp'
          : m.contains('gif')
          ? 'gif'
          : m.startsWith('image/')
          ? 'jpg'
          : '';
    }
    final video = _videoExts.contains(ext);
    if (!video && !_imageExts.contains(ext)) return false;
    final manager = DownloadManager.instance;
    final uid = 'sh${DateTime.now().microsecondsSinceEpoch}';
    var title = p.basenameWithoutExtension(name).trim();
    if (title.isEmpty || title == 'shared') {
      final t = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      title =
          'Shared ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
    }
    final size = await source.length();
    if (video) {
      final item = WorkItem({
        'id': uid,
        'title': title,
        'cover': '',
        'mediaKind': 'video',
      }, localSource);
      final episode = Chapter('1', title);
      final dir = manager.webVideoDirectory(item, episode);
      await dir.create(recursive: true);
      final target = File(p.join(dir.path, 'video.$ext'));
      await source.copy(target.path);
      return manager.registerWebVideo(item, episode, target);
    }
    final dir = Directory(
      p.join(manager.root.path, safeFileName(localSource), safeFileName(uid)),
    );
    final chapterDir = Directory(p.join(dir.path, safeFileName('_')));
    await chapterDir.create(recursive: true);
    final image = File(p.join(chapterDir.path, '0001.img'));
    await source.copy(image.path);
    await File(p.join(chapterDir.path, 'pages.json')).writeAsString(
      jsonEncode({
        'title': title,
        'pages': [
          {'index': 0, 'file': '0001.img'},
        ],
      }),
    );
    final item = WorkItem({
      'id': uid,
      'title': title,
      'cover': image.uri.toString(),
      'pages': 1,
    }, localSource);
    await File(
      p.join(dir.path, 'work.json'),
    ).writeAsString(jsonEncode(item.toJson()));
    manager.addCompleted(
      DownloadTask(
        media: DownloadMedia.comic,
        item: item,
        chapters: [Chapter('_', title)],
        dir: dir.path,
        status: DownloadStatus.done,
        done: 1,
        total: 1,
        bytes: size,
        completed: {'_'},
      ),
    );
    return true;
  } catch (_) {
    return false;
  } finally {
    if (deleteSource) {
      try {
        await source.delete();
      } catch (_) {}
    }
  }
}
