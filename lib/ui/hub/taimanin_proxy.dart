import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../../core/storage.dart';

/// Taimanin viewers run on the user's own PC (taimanin_server.py). The app blocks plain HTTP
/// except for 127.0.0.1, so the WebView talks to this loopback proxy and the proxy (dart:io)
/// forwards to the PC. Only private-network IP literals are accepted as the upstream.
class TaimaninServer {
  TaimaninServer._();

  static const defaultPort = 8890;
  static final _store = JsonStore('taimanin_server.json');

  /// Reads the saved "ip:port" text, or '' when nothing is saved.
  static Future<String> loadSaved() async {
    final data = await _store.load();
    if (data is Map && data['address'] is String) {
      return data['address'] as String;
    }
    return '';
  }

  static Future<void> save(String address) async {
    _store.save({'address': address.trim()});
    await _store.flush();
  }

  /// Accepts "192.168.1.5", "192.168.1.5:8890" or "http://192.168.1.5:8890/".
  /// Returns null unless the host is a private / loopback IPv4 literal and the port is valid.
  static Uri? parse(String text) {
    var value = text.trim();
    if (value.isEmpty) return null;
    if (!value.contains('://')) value = 'http://$value';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) return null;
    final address = InternetAddress.tryParse(uri.host);
    if (address == null || address.type != InternetAddressType.IPv4) {
      return null;
    }
    if (!_isPrivate(address)) return null;
    final port = uri.hasPort ? uri.port : defaultPort;
    if (port < 1 || port > 65535) return null;
    return Uri(scheme: 'http', host: address.address, port: port);
  }

  static bool _isPrivate(InternetAddress a) {
    if (a.isLoopback) return true;
    final b = a.rawAddress;
    if (b.length != 4) return false;
    if (b[0] == 10) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true; // CGNAT / Tailscale
    return false;
  }
}

/// A short-lived reverse proxy: http://127.0.0.1:PORT/TOKEN/... -> http://PC:8890/...
class TaimaninProxy {
  TaimaninProxy(this.upstream);

  final Uri upstream;
  final String _token = List.generate(
    24,
    (_) => Random.secure().nextInt(256),
  ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  final HttpClient _client = HttpClient()
    ..autoUncompress = false // pass gzip through; the WebView unpacks it
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 15)
    ..findProxy = ((_) => 'DIRECT'); // never route LAN traffic through a configured proxy
  HttpServer? _server;
  bool _closed = false;

  static const _forwardRequestHeaders = [
    'range',
    'accept',
    'accept-encoding',
    'if-none-match',
  ];
  static const _forwardResponseHeaders = [
    HttpHeaders.contentTypeHeader,
    HttpHeaders.contentEncodingHeader,
    HttpHeaders.contentRangeHeader,
    HttpHeaders.acceptRangesHeader,
    HttpHeaders.cacheControlHeader,
    HttpHeaders.etagHeader,
  ];

  /// Starts listening on loopback and returns the base URL for [route] ("rpgx", "taba", "otogi").
  Future<Uri> start(String route) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('closed');
    }
    _server = server;
    server.listen((request) => unawaited(_serve(request)));
    return Uri.parse('http://127.0.0.1:${server.port}/$_token/$route/');
  }

  Future<void> close() async {
    _closed = true;
    _client.close(force: true);
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final prefix = '/$_token/';
      final path = request.uri.path;
      if ((request.method != 'GET' && request.method != 'HEAD') ||
          !path.startsWith(prefix)) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final target = upstream.replace(
        path: '/${path.substring(prefix.length)}',
        query: request.uri.hasQuery ? request.uri.query : null,
      );
      final outgoing = await _client.openUrl(request.method, target);
      outgoing.followRedirects = false;
      // Only ask for gzip when the WebView did.
      outgoing.headers.removeAll(HttpHeaders.acceptEncodingHeader);
      for (final name in _forwardRequestHeaders) {
        final value = request.headers.value(name);
        if (value != null) outgoing.headers.set(name, value);
      }
      final incoming = await outgoing.close();
      response.statusCode = incoming.statusCode;
      for (final name in _forwardResponseHeaders) {
        final value = incoming.headers.value(name);
        if (value != null) response.headers.set(name, value);
      }
      final location = incoming.headers.value(HttpHeaders.locationHeader);
      if (location != null && location.startsWith('/')) {
        response.headers.set(HttpHeaders.locationHeader, '/$_token$location');
      }
      if (incoming.contentLength >= 0) {
        response.contentLength = incoming.contentLength;
      }
      if (request.method == 'HEAD') {
        await response.close();
        await incoming.drain<void>();
        return;
      }
      await response.addStream(incoming);
      await response.close();
    } catch (_) {
      // The WebView cancels requests all the time (seeking, leaving the page); a failed
      // forward must not crash the app. Try to tell the WebView, ignore if already sent.
      try {
        response.statusCode = HttpStatus.badGateway;
        await response.close();
      } catch (_) {}
    }
  }
}
