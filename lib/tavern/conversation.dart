import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/localization.dart';
import '../core/settings.dart';
import 'client.dart';
import 'expressions.dart';
import 'models.dart';
import 'store.dart';
import 'worldbook_terms.dart';

/// 页面只呈现状态；生成、取消和保存共用一条有序的会话事务链。
class TavernConversation extends ChangeNotifier {
  TavernConversation(TavernSession original, {bool persist = true})
    : session = TavernSession.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map,
      ),
      ephemeral = !persist || AppSettings.instance.incognito {
    _privacy = AppSettings.instance.watch({'incognito'});
    _privacy.addListener(_privacyChanged);
    _recoverReply();
  }

  final TavernSession session;
  bool ephemeral;
  bool busy = false;
  bool unsaved = false;
  bool trimmed = false;
  bool unsupportedLore = false;
  int matched = 0;
  int? totalTokens;
  String draft = '';
  String lastPrompt = '';
  TavernApiException? failure;
  TavernGeneration? _generation;
  bool _disposed = false;
  late final Listenable _privacy;
  Future<void> _writes = Future.value();
  Timer? _draftSave;
  Completer<void>? _finished;

  Future<void> stopAndSave() async {
    cancel();
    await _finished?.future;
    await save();
  }

  void _recoverReply() {
    final pending = session.pendingReply;
    if (pending == null) return;
    final message = <String, String>{
      'role': 'assistant',
      'content': pending['content'] ?? '',
      'status': 'cancelled',
      if (pending['name'] != null) 'name': pending['name']!,
    };
    if (message['content']!.isNotEmpty) {
      if (pending['mode'] == 'regenerate' && session.messages.isNotEmpty) {
        session.alternatives
            .putIfAbsent('${session.messages.length - 1}', () => [])
            .add(message);
      } else {
        session.messages.add(message);
      }
    }
    session.pendingReply = null;
  }

  void updateInput(String text) {
    session.inputDraft = text;
    _draftSave?.cancel();
    _draftSave = Timer(const Duration(milliseconds: 500), checkpoint);
  }

  Future<void> checkpoint() async {
    try {
      await save();
    } catch (_) {
      // 统一通过 unsaved 状态提供重试入口。
    }
  }

  void _privacyChanged() {
    ephemeral = ephemeral || AppSettings.instance.incognito;
    if (ephemeral) unsaved = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> save() {
    _draftSave?.cancel();
    final snapshot = TavernSession.fromJson(
      jsonDecode(jsonEncode(session.toJson())) as Map,
    );
    final write = _writes.then((_) => _saveSnapshot(snapshot));
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _saveSnapshot(TavernSession snapshot) async {
    // 一旦进入无痕，本页所有后续变更均不补写到原会话。
    ephemeral = ephemeral || AppSettings.instance.incognito;
    if (!ephemeral) {
      try {
        await TavernStore.instance.putSession(snapshot, existingOnly: true);
        session.updatedAt = snapshot.updatedAt;
      } catch (_) {
        unsaved = true;
        _notify();
        rethrow;
      }
    }
    unsaved = false;
    _notify();
  }

  Future<void> edit(int index, String text) async {
    if (busy || text.trim().isEmpty) return;
    session.messages[index] = {
      ...session.messages[index],
      'role': session.messages[index]['role']!,
      'content': text,
    };
    session.alternatives.remove('$index');
    await save();
  }

  Future<void> truncate(int index) async {
    if (busy) return;
    session.messages.removeRange(index, session.messages.length);
    session.alternatives.removeWhere(
      (key, _) => (int.tryParse(key) ?? index) >= index,
    );
    await save();
  }

  void cancel() => _generation?.cancel();

  Future<void> nextAlternative(int index) async {
    if (busy) return;
    final options = session.alternatives['$index'];
    if (options == null || options.isEmpty) return;
    options.add(Map.of(session.messages[index]));
    session.messages[index] = options.removeAt(0);
    await save();
  }

  Future<TavernSession> branch(int index) async {
    final data = session.toJson();
    data['id'] = const Uuid().v4();
    data['parentId'] = session.id;
    data['inputDraft'] = '';
    data.remove('pendingReply');
    final copy = TavernSession.fromJson(jsonDecode(jsonEncode(data)) as Map);
    copy.messages.removeRange(index + 1, copy.messages.length);
    copy.alternatives.removeWhere(
      (key, _) => (int.tryParse(key) ?? index + 1) > index,
    );
    if (!ephemeral) await TavernStore.instance.putSession(copy);
    return copy;
  }

  /// 让 AI 为用户下一步提出几个简短选项；不修改会话，也不占用 busy 状态。
  Future<List<String>> suggestChoices() async {
    if (session.messages.isEmpty ||
        session.messages.last['role'] != 'assistant') {
      return const [];
    }
    await TavernApiSettings.instance.load();
    final config = TavernApiSettings.instance.config;
    if (!config.configured) throw const TavernApiException('configuration');
    final promptSession = TavernSession.fromJson(
      jsonDecode(jsonEncode(session.toJson())) as Map,
    );
    final books = <TavernResource>[];
    for (final uid in promptSession.books) {
      final saved = await TavernStore.instance.get(uid);
      if (saved != null) books.add(saved.resource);
    }
    final prompt = await buildTranslatedTavernPrompt(
      promptSession,
      books,
      config: config,
      continuation: true,
    );
    final messages = [...prompt.messages];
    if (messages.isNotEmpty &&
        (messages.last['content'] ?? '').startsWith('Continue the story')) {
      messages.removeLast();
    }
    messages.add({
      'role': 'user',
      'content':
          'Stop roleplaying. Based on the story so far, propose exactly 3 distinct short options for what the user could do or say next, written from the user\'s point of view, each under 20 words, in the same language as the story. Output only a JSON array of 3 strings, nothing else.',
    });
    final key = await TavernApiSettings.instance.apiKey();
    final generation = TavernGeneration();
    var out = '';
    await for (final delta in generation.send(
      config: config,
      apiKey: key,
      messages: messages,
    )) {
      out += delta;
    }
    final match = RegExp(r'\[[\s\S]*\]').firstMatch(out);
    if (match != null) {
      try {
        final list = jsonDecode(match.group(0)!) as List;
        final items = [
          for (final e in list)
            if (e is String && e.trim().isNotEmpty) e.trim(),
        ];
        if (items.isNotEmpty) return items.take(4).toList();
      } catch (_) {}
    }
    return [
      for (final line in out.split('\n'))
        if (line.trim().replaceFirst(RegExp(r'^[-*\d.\s)]+'), '').isNotEmpty)
          line.trim().replaceFirst(RegExp(r'^[-*\d.\s)]+'), ''),
    ].take(4).toList();
  }

  Future<void> generate({
    String? text,
    bool regenerate = false,
    bool continuation = false,
  }) async {
    if (busy || unsaved) return;
    busy = true;
    _finished = Completer<void>();
    failure = null;
    draft = '';
    trimmed = false;
    _notify();
    final generation = _generation = TavernGeneration();
    Map<String, String>? previous;
    var started = false;
    var speakerName = TavernResource(
      kind: 'character',
      raw: session.speakingCard,
    ).name;
    var lastCheckpoint = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await TavernApiSettings.instance.load();
      final config = TavernApiSettings.instance.config;
      if (!config.configured) throw const TavernApiException('configuration');
      if (text != null && text.trim().isNotEmpty) {
        session.inputDraft = '';
        session.messages.add({
          'role': 'user',
          'content': text.trim(),
          'name': session.userName,
        });
        await save();
      }
      if (regenerate || continuation) {
        if (session.messages.isEmpty ||
            session.messages.last['role'] != 'assistant') {
          return;
        }
        previous = Map.of(session.messages.last);
      }
      final promptSession = TavernSession.fromJson(
        jsonDecode(jsonEncode(session.toJson())) as Map,
      );
      if (previous != null &&
          previous['name'] != null &&
          previous['name'] != speakerName) {
        final id = session.cast.entries
            .where(
              (e) =>
                  TavernResource(kind: 'character', raw: e.value).name ==
                  previous!['name'],
            )
            .firstOrNull
            ?.key;
        promptSession.speaker = id ?? '';
        speakerName = TavernResource(
          kind: 'character',
          raw: promptSession.speakingCard,
        ).name;
      }
      if (regenerate) promptSession.messages.removeLast();
      final books = <TavernResource>[];
      for (final uid in promptSession.books) {
        final saved = await TavernStore.instance.get(uid);
        if (saved == null) throw const TavernApiException('book_missing');
        books.add(saved.resource);
      }
      unsupportedLore = [
        TavernResource(kind: 'character', raw: session.card),
        ...books,
      ].any((r) => r.hasUnsupportedLore);
      await WorldbookTerms.instance.ensureLoaded(
        AppLocalizations.localeKey(AppLocalizations.instance.locale),
      );
      promptSession.imageTags = TavernExpressions.describe(
        await TavernExpressions.load(session.resourceUid),
      );
      final prompt = await buildTranslatedTavernPrompt(
        promptSession,
        books,
        config: config,
        continuation: continuation,
      );
      lastPrompt = [
        config.model,
        for (final message in prompt.messages)
          "${message['role']}\n${message['content']}",
      ].join('\n\n');
      matched = prompt.matchedEntries;
      trimmed = prompt.trimmedHistory;
      final key = await TavernApiSettings.instance.apiKey();
      started = true;
      final reference = session.messages.reversed
          .where((m) => m['role'] == 'assistant')
          .map((m) => m['content'] ?? '')
          .firstOrNull;
      var attempt = 0;
      while (true) {
      await for (final delta in generation.send(
        config: attempt == 0
            ? config
            : TavernApiConfig(
                baseUrl: config.baseUrl,
                model: config.model,
                temperature: (config.temperature + 0.3).clamp(0.0, 2.0),
                maxTokens: config.maxTokens,
                secretRef: config.secretRef,
                contextTokens: config.contextTokens,
                systemPrompt: config.systemPrompt,
                frequencyPenalty: config.frequencyPenalty,
                presencePenalty: config.presencePenalty,
              ),
        apiKey: key,
        messages: attempt == 0
            ? prompt.messages
            : [
                ...prompt.messages,
                {
                  'role': 'user',
                  'content':
                      'Your previous attempt repeated an earlier reply. Write a clearly different reply that responds to the latest user message and moves the scene forward. Do not reuse earlier sentences.',
                },
              ],
      )) {
        draft += delta;
        session.pendingReply = {
          'content': draft,
          'name': speakerName,
          'mode': regenerate
              ? 'regenerate'
              : continuation
              ? 'continuation'
              : 'reply',
        };
        final now = DateTime.now();
        if (now.difference(lastCheckpoint).inSeconds >= 2) {
          lastCheckpoint = now;
          unawaited(checkpoint());
        }
        _notify();
      }
      if (attempt == 0 &&
          reference != null &&
          isNearDuplicate(draft, reference)) {
        attempt++;
        draft = '';
        session.pendingReply = null;
        _notify();
        continue;
      }
      break;
      }
    } catch (error) {
      failure = error is TavernApiException
          ? error
          : const TavernApiException('network');
    } finally {
      session.pendingReply = null;
      totalTokens = generation.totalTokens;
      if (started && draft.isNotEmpty) {
        // 重生成失败保留旧回复；新消息和续写保留已经收到的文本。
        if (!regenerate || failure == null) {
          final message = <String, String>{
            'role': 'assistant',
            'name': speakerName,
            'content': draft,
            'status':
                failure?.code ??
                (generation.finishReason == 'length' ? 'length' : 'complete'),
          };
          // 续写作为新的消息块追加，不改动上一条回复。
          if (previous != null && !continuation) session.messages.removeLast();
          if (regenerate && previous != null) {
            session.alternatives
                .putIfAbsent('${session.messages.length}', () => [])
                .add(previous);
          }
          session.messages.add(message);
        }
      }
      draft = '';
      if (started) await checkpoint();
      busy = false;
      _generation = null;
      _finished?.complete();
      _finished = null;
      _notify();
    }
  }

  @override
  void dispose() {
    _draftSave?.cancel();
    _disposed = true;
    _privacy.removeListener(_privacyChanged);
    cancel();
    super.dispose();
  }
}


/// 字符 4-gram 相似度，适用于泰语等无空格语言。
bool isNearDuplicate(String a, String b) {
  String norm(String t) => t.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  final x = norm(a);
  final y = norm(b);
  if (x.length < 20 || y.length < 20) return false;
  if (x == y) return true;
  Set<String> grams(String t) => {
    for (var i = 0; i + 4 <= t.length; i++) t.substring(i, i + 4),
  };
  final gx = grams(x);
  final gy = grams(y);
  final inter = gx.intersection(gy).length;
  final union = gx.length + gy.length - inter;
  return union > 0 && inter / union > 0.8;
}
