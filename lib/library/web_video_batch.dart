import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as pth;

import '../core/models.dart';
import '../engine/http_service.dart';
import '../engine/source_manager.dart';
import '../ui/web/web_playback_policy.dart';
import 'downloads.dart';

/// Saves several episodes of a web-player work into the app downloads, one after another.
/// The current episode can be given as an already known file address; the others are
/// resolved by an invisible web player that runs the same page script as the visible one.
class WebVideoBatch {
  WebVideoBatch._();
  static final instance = WebVideoBatch._();

  bool running = false;

  /// Works from these sources are played by a web page, so their episodes are saved by this class.
  static bool supports(String source) => source == 'anifume';

  /// Returns how many episodes were saved. [onProgress] gets (episode index, total, fraction).
  Future<int> run(
    WorkDetail work,
    List<Chapter> episodes, {
    String? knownId,
    Uri? knownUri,
    String? knownReferer,
    void Function(int index, int total, double? fraction)? onProgress,
  }) async {
    if (running) return 0;
    running = true;
    var saved = 0;
    final item = work.toItem();
    final manager = DownloadManager.instance;
    try {
      for (var i = 0; i < episodes.length; i++) {
        final episode = episodes[i];
        onProgress?.call(i, episodes.length, null);
        var began = false;
        File? part;
        try {
          Uri? uri;
          String? referer;
          if (knownUri != null && episode.id == knownId) {
            uri = knownUri;
            referer = knownReferer;
          } else {
            final found = await _resolve(work, episode);
            uri = found?.$1;
            referer = found?.$2;
          }
          if (uri == null) throw const FormatException('no video address');
          if (!manager.beginWebVideo(item, episode)) {
            throw const FormatException('unsupported');
          }
          began = true;
          final dir = manager.webVideoDirectory(item, episode);
          await dir.create(recursive: true);
          final target = File(pth.join(dir.path, 'video_web.mp4'));
          part = File('${target.path}.part');
          var last = DateTime.now();
          await Dio().download(
            uri.toString(),
            part.path,
            onReceiveProgress: (done, total) {
              if (total <= 0) return;
              final now = DateTime.now();
              if (now.difference(last).inMilliseconds < 400) return;
              last = now;
              manager.progressWebVideo(item, done / total);
              onProgress?.call(i, episodes.length, done / total);
            },
            options: Options(
              headers: {
                if (referer != null) 'Referer': referer,
                'User-Agent': HttpService.instance.userAgent,
              },
              receiveTimeout: const Duration(minutes: 30),
            ),
          );
          if (await part.length() == 0) {
            throw const FileSystemException('empty');
          }
          if (await target.exists()) await target.delete();
          await part.rename(target.path);
          part = null;
          if (manager.registerWebVideo(item, episode, target)) saved++;
        } catch (_) {
          if (began) manager.failWebVideo(item, episode);
        } finally {
          try {
            await part?.delete();
          } catch (_) {}
        }
      }
    } finally {
      running = false;
    }
    return saved;
  }

  /// Opens the episode in an invisible web view and waits for the player's file address.
  Future<(Uri, String)?> _resolve(WorkDetail work, Chapter episode) async {
    HeadlessInAppWebView? view;
    try {
      final target = await SourceManager.instance.webVideo(
        work.source,
        work.id,
        episodeId: episode.id,
      );
      final policy = WebPlaybackPolicy.fromJson(target);
      final script = policy.script;
      if (script == null) return null;
      view = HeadlessInAppWebView(
        initialSize: const Size(720, 405),
        initialUrlRequest: URLRequest(
          url: WebUri(policy.url.toString()),
          headers: policy.referer == null ? null : {'Referer': policy.referer!},
        ),
        initialUserScripts: UnmodifiableListView([
          UserScript(
            source: script,
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
            forMainFrameOnly: true,
          ),
        ]),
        initialSettings: InAppWebViewSettings(
          userAgent: HttpService.instance.userAgent,
          thirdPartyCookiesEnabled: policy.thirdPartyCookies,
          javaScriptBridgeEnabled: false,
          useShouldOverrideUrlLoading: true,
          regexToCancelSubFramesLoading: policy.blockedFramePattern,
          mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
          mediaPlaybackRequiresUserGesture: false,
          allowFileAccess: false,
          allowContentAccess: false,
        ),
        shouldOverrideUrlLoading: (_, action) async {
          final uri = Uri.tryParse(action.request.url?.toString() ?? '');
          final ok =
              uri != null &&
              (action.isForMainFrame
                  ? policy.allowsMainFrame(uri)
                  : policy.allowsFrame(uri));
          return ok
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL;
        },
        onCreateWindow: (_, __) async => false,
      );
      await view.run();
      final controller = view.webViewController;
      if (controller == null) return null;
      final referer = '${policy.url.scheme}://${policy.url.host}/';
      for (var tick = 0; tick < 80; tick++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        try {
          // Keep it silent while it runs in the background.
          await controller.evaluateJavascript(
            source:
                "(function(){var f=document.querySelector('iframe.__pkf');"
                "var v=f&&f.contentDocument&&f.contentDocument.querySelector('video');"
                'if(v){v.muted=true;v.volume=0;}})()',
          );
          if (tick == 6 || tick == 16 || tick == 28) {
            await controller.evaluateJavascript(
              source: 'window.__pkPlay && window.__pkPlay()',
            );
          }
          final raw = await controller.evaluateJavascript(
            source: 'window.__pkSrc ? window.__pkSrc() : ""',
          );
          final uri = Uri.tryParse('${raw ?? ''}');
          if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
            return (uri, referer);
          }
        } catch (_) {}
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        await view?.dispose();
      } catch (_) {}
    }
  }
}
