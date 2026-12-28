import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../library/telegram_link.dart';
import '../widgets/common.dart';

/// The last link text we already acted on (or declined), so the clipboard prompt is not repeated.
String? lastHandledClipboard;

/// Downloads the Telegram post behind [text] and reports progress with toasts.
Future<void> downloadTelegramLinkUi(BuildContext context, String text) async {
  final link = parseTelegramPostLink(text);
  lastHandledClipboard = text;
  if (link == null) {
    context.toast('ลิงก์นี้ยังไม่รองรับ (รองรับลิงก์โพสต์ t.me)');
    return;
  }
  context.toast('กำลังโหลดโพสต์ ${link.message}…');
  try {
    final n = await downloadTelegramPost(link.target, link.message);
    if (!context.mounted) return;
    context.toast(
      n > 0
          ? 'บันทึก $n ไฟล์ในหน้าดาวน์โหลดแล้ว'
          : 'ไม่พบโพสต์หรือไม่มีวิดีโอ/รูป (ต้องล็อกอิน Telegram ในแอปและเข้าถึงช่องได้)',
    );
  } catch (e) {
    if (context.mounted) {
      context.toast('โหลดไม่สำเร็จ: ${e.toString().split('\n').first}');
    }
  }
}

/// Reads the clipboard and downloads the t.me post link it holds.
Future<void> pasteTelegramLink(BuildContext context) async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final text = data?.text ?? '';
  if (!context.mounted) return;
  if (parseTelegramPostLink(text) == null) {
    context.toast('ไม่พบลิงก์โพสต์ t.me ในคลิปบอร์ด (คัดลอกลิงก์จาก Telegram ก่อน)');
    return;
  }
  await downloadTelegramLinkUi(context, text);
}

/// When the app comes to the foreground with a new t.me post link on the clipboard,
/// asks whether to download it.
Future<void> offerClipboardTelegramLink(BuildContext context) async {
  await Future<void>.delayed(const Duration(milliseconds: 500));
  if (!context.mounted) return;
  final String text;
  try {
    text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
  } catch (_) {
    return;
  }
  if (text.isEmpty || text == lastHandledClipboard) return;
  final link = parseTelegramPostLink(text);
  if (link == null || !context.mounted) return;
  lastHandledClipboard = text;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('ดาวน์โหลดโพสต์ Telegram?'),
      content: Text('พบลิงก์ในคลิปบอร์ด\n${link.target} / ${link.message}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('ไม่'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('ดาวน์โหลด'),
        ),
      ],
    ),
  );
  if (yes == true && context.mounted) {
    await downloadTelegramLinkUi(context, text);
  }
}
