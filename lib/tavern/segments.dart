/// 把模型回复切成「旁白 / 对白」短段，便于逐段阅读；并读取 [img: 标签] 指令。
class TavernSegment {
  const TavernSegment({
    required this.dialogue,
    required this.speaker,
    required this.text,
    this.image,
  });
  final bool dialogue;
  final String speaker;
  final String text;
  final String? image;
}

final _imageTag = RegExp(
  r'\[\s*(?:img|image|pic|ภาพ|图|图片)\s*[:：]\s*([^\]\n]{1,40}?)\s*\]',
  caseSensitive: false,
);

final _speakerPrefix = RegExp(
  r'^\s*(?:\*\*)?([^\s:：*"“「『\[\]()]{1,24})(?:\*\*)?\s*[:：]\s*(.*)$',
);

/// 去掉图片指令，用于普通显示。
String stripTavernTags(String text) =>
    text.replaceAll(_imageTag, '').replaceAll(RegExp(r'[ \t]+\n'), '\n');

List<String> _chunk(String text, {int max = 280}) {
  final t = text.trim();
  if (t.length <= max) return [t];
  final out = <String>[];
  var buffer = StringBuffer();
  for (final sentence in t.split(RegExp(r'(?<=[.!?。！？…\n])\s*'))) {
    if (sentence.trim().isEmpty) continue;
    if (buffer.length + sentence.length > max && buffer.isNotEmpty) {
      out.add(buffer.toString().trim());
      buffer = StringBuffer();
    }
    buffer.write(buffer.isEmpty ? sentence : ' $sentence');
  }
  if (buffer.isNotEmpty) out.add(buffer.toString().trim());
  return out;
}

List<TavernSegment> splitTavernMessage(
  String content, {
  String defaultSpeaker = '',
}) {
  final segments = <TavernSegment>[];
  String? image;
  void add(bool dialogue, String speaker, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    for (final part in _chunk(t)) {
      if (part.isEmpty) continue;
      segments.add(
        TavernSegment(
          dialogue: dialogue,
          speaker: speaker,
          text: part,
          image: image,
        ),
      );
    }
  }

  for (var line in content.split('\n')) {
    if (line.trim().isEmpty) continue;
    String? lineImage;
    line = line.replaceAllMapped(_imageTag, (m) {
      lineImage = m.group(1)!.trim().toLowerCase();
      return '';
    });
    if (lineImage != null) image = lineImage;
    line = line.trim();
    if (line.isEmpty) continue;
    var speaker = defaultSpeaker;
    var prefixed = false;
    final prefix = _speakerPrefix.firstMatch(line);
    if (prefix != null && prefix.group(2)!.trim().isNotEmpty) {
      speaker = prefix.group(1)!;
      line = prefix.group(2)!;
      prefixed = true;
    }
    final pattern = RegExp(
      r'"([^"]+)"|“([^”]+)”|「([^」]+)」|『([^』]+)』|\*{1,2}([^*]+)\*{1,2}',
    );
    var cursor = 0;
    for (final m in pattern.allMatches(line)) {
      if (m.start > cursor) {
        add(prefixed, speaker, line.substring(cursor, m.start));
      }
      final narration = m.group(5);
      if (narration != null) {
        add(false, '', narration);
      } else {
        add(true, speaker, m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4)!);
      }
      cursor = m.end;
    }
    if (cursor < line.length) add(prefixed, speaker, line.substring(cursor));
  }
  if (segments.isEmpty && content.trim().isNotEmpty) {
    segments.add(
      TavernSegment(
        dialogue: false,
        speaker: '',
        text: stripTavernTags(content).trim(),
      ),
    );
  }
  return segments;
}
