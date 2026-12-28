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
    final clean = sanitize(tag);
    if (clean.isEmpty) return;
    final dir = _dir(uid);
    await dir.create(recursive: true);
    await writeFileAtomic(File(p.join(dir.path, '$clean.img')), bytes);
  }

  static Future<void> remove(String uid, String tag) async {
    final file = File(p.join(_dir(uid).path, '${sanitize(tag)}.img'));
    if (await file.exists()) await file.delete();
  }
}
