import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core/storage.dart';

/// 角色的表情 / 背景图片：按角色资源 uid 存放在应用数据目录，文件名即标签。
class TavernExpressions {
  static Directory _dir(String uid) => Directory(
    p.join(AppPaths.data.path, 'tavern_expressions', safeFileName(uid)),
  );

  static String sanitize(String tag) {
    final t = tag.trim().toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}_]+', unicode: true),
      '_',
    );
    return t.replaceAll(RegExp(r'^_+|_+$'), '');
  }

  /// 文件键：主角色为 `tag`，其他角色为 `角色~tag`。
  static String key(String character, String tag) {
    final c = sanitize(character);
    final t = sanitize(tag);
    return c.isEmpty ? t : '$c~$t';
  }

  /// 取出某个角色的图片集合（键为不带前缀的标签）；空字符串表示主角色。
  static Map<String, File> forCharacter(Map<String, File> all, String character) {
    final c = sanitize(character);
    final out = <String, File>{};
    for (final e in all.entries) {
      final i = e.key.indexOf('~');
      if (c.isEmpty && i < 0) out[e.key] = e.value;
      if (c.isNotEmpty && i > 0 && e.key.substring(0, i) == c) {
        out[e.key.substring(i + 1)] = e.value;
      }
    }
    return out;
  }

  static List<String> characters(Map<String, File> all) => {
    for (final k in all.keys)
      if (k.contains('~')) k.substring(0, k.indexOf('~')),
  }.toList()..sort();

  /// 给提示词用的说明：每个有图片的角色一行。
  static String describe(Map<String, File> all) {
    final parts = <String>[];
    final main = forCharacter(all, '').keys.toList()..sort();
    if (main.isNotEmpty) parts.add('default: ${main.join(', ')}');
    for (final c in characters(all)) {
      parts.add('$c: ${(forCharacter(all, c).keys.toList()..sort()).join(', ')}');
    }
    return parts.join('; ');
  }

  static Future<Map<String, File>> load(String uid) async {
    final dir = _dir(uid);
    if (!await dir.exists()) return {};
    final out = <String, File>{};
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.img')) {
        out[p.basenameWithoutExtension(entity.path)] = entity;
      }
    }
    return out;
  }

  static Future<void> put(String uid, String tag, Uint8List bytes) async {
    final clean = tag.contains('~') ? tag : sanitize(tag);
    if (clean.isEmpty) return;
    final dir = _dir(uid);
    await dir.create(recursive: true);
    await writeFileAtomic(File(p.join(dir.path, '$clean.img')), bytes);
  }

  static Future<void> remove(String uid, String tag) async {
    final file = File(p.join(_dir(uid).path, '${tag.contains('~') ? tag : sanitize(tag)}.img'));
    if (await file.exists()) await file.delete();
  }
}
