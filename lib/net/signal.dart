import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'protocol.dart';

/// One message from another device.
class Signal {
  final String from;
  final Map<String, dynamic> data;

  /// The address it came from.
  final String address;
  const Signal(this.from, this.data, this.address);

  String get type => data['t'] as String? ?? '';
}

/// The small HTTP server every device runs on the local network:
///
/// * `GET /hello` - who this is, the same fields as a discovery beacon
/// * `GET /avatar` - the profile picture (JPEG)
/// * `GET /ws?id=<caller>` - a WebSocket for call set-up messages
///
/// Calls themselves go peer to peer through WebRTC; this only carries the
/// offers, answers and network candidates that start them.
class SignalHub {
  final Beacon Function() me;
  final Uint8List? Function() avatar;

  /// A device opened a connection and said who it is.
  final void Function(Beacon b, String address)? onHello;

  /// A connection this device opened to [url] worked.
  final void Function(String peerId, String url)? onConnected;

  HttpServer? _server;
  final Map<String, WebSocket> _socks = {};

  /// For connections this device opened: the URL each one went to.
  final Map<WebSocket, String> _opened = {};
  final _messages = StreamController<Signal>.broadcast();
  final Map<String, Future<WebSocket?>> _connecting = {};

  SignalHub({required this.me, required this.avatar, this.onHello, this.onConnected});

  Stream<Signal> get messages => _messages.stream;
  int get port => _server?.port ?? 0;
  bool get running => _server != null;

  /// Starts on [signalPort], or the next free port after it.
  Future<void> start({int first = signalPort, InternetAddress? bind}) async {
    if (_server != null) return;
    for (var p = first; p < first + 20; p++) {
      try {
        _server = await HttpServer.bind(bind ?? InternetAddress.anyIPv4, p);
        break;
      } on SocketException {
        continue;
      }
    }
    _server ??= await HttpServer.bind(bind ?? InternetAddress.anyIPv4, 0);
    _server!.listen(_handle, onError: (_) {});
  }

  Future<void> stop() async {
    for (final s in _socks.values) {
      try {
        await s.close();
      } catch (_) {}
    }
    _socks.clear();
    _opened.clear();
    await _server?.close(force: true);
    _server = null;
  }

  /// Drops every connection and listens again on the same port: after a
  /// network change the old ones may be stuck on the old network.
  Future<void> restart({InternetAddress? bind}) async {
    if (_server == null) return;
    final p = port;
    await stop();
    await start(first: p, bind: bind);
  }

  Future<void> _handle(HttpRequest r) async {
    try {
      final res = r.response;
      switch (r.uri.path) {
        case '/hello':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode(me().toJson()));
          await res.close();
        case '/avatar':
          final a = avatar();
          if (a == null) {
            res.statusCode = HttpStatus.notFound;
          } else {
            res.headers.contentType = ContentType('image', 'jpeg');
            res.headers.set('Cache-Control', 'no-store');
            res.add(a);
          }
          await res.close();
        case '/ws':
          final id = r.uri.queryParameters['id'] ?? '';
          if (id.isEmpty || !WebSocketTransformer.isUpgradeRequest(r)) {
            res.statusCode = HttpStatus.badRequest;
            await res.close();
            return;
          }
          final ws = await WebSocketTransformer.upgrade(r);
          ws.pingInterval = const Duration(seconds: 10);
          _attach(id, ws, r.connectionInfo?.remoteAddress.address ?? '');
        default:
          res.statusCode = HttpStatus.notFound;
          res.write('Quantum Intercom');
          await res.close();
      }
    } catch (_) {
      // A bad request from the network must never stop the server.
    }
  }

  void _attach(String id, WebSocket ws, String address, {String? url}) {
    _socks[id] = ws;
    if (url != null) _opened[ws] = url;
    ws.listen((raw) {
      if (raw is! String || raw.length > 256 * 1024) return;
      try {
        final m = jsonDecode(raw);
        if (m is! Map<String, dynamic>) return;
        if (m['t'] == Msg.hello) {
          final b = Beacon.fromJson({...m, 'app': appTag});
          if (b != null && b.id == id) onHello?.call(b, address);
          return;
        }
        _messages.add(Signal(id, m, address));
      } catch (_) {}
    }, onDone: () {
      _opened.remove(ws);
      if (identical(_socks[id], ws)) _socks.remove(id);
    }, onError: (_) {
      _opened.remove(ws);
      if (identical(_socks[id], ws)) _socks.remove(id);
    }, cancelOnError: true);
  }

  Map<String, dynamic> _helloMsg() => {...me().toJson(), 't': Msg.hello};

  /// An open connection to [peerId] that still fits [urls]: one the other
  /// device opened, or one this device opened to an address it still has.
  /// A connection to an address the device no longer has is closed, so the
  /// next one goes to where it is now.
  WebSocket? _usable(String peerId, List<String> urls) {
    final open = _socks[peerId];
    if (open == null || open.readyState != WebSocket.open) return null;
    final to = _opened[open];
    if (to == null || urls.contains(to)) return open;
    _socks.remove(peerId);
    _opened.remove(open);
    open.close();
    return null;
  }

  Future<WebSocket?> _socket(String peerId, List<String> urls) {
    final open = _usable(peerId, urls);
    if (open != null) return Future.value(open);
    return _connecting[peerId] ??= () async {
      try {
        // Each address in turn: a device on two networks answers on one.
        for (final url in urls) {
          try {
            final ws = await WebSocket.connect(
              '${url.replaceFirst('http', 'ws')}/ws?id=${Uri.encodeQueryComponent(me().id)}',
            ).timeout(const Duration(seconds: 4));
            ws.pingInterval = const Duration(seconds: 10);
            ws.add(jsonEncode(_helloMsg()));
            _attach(peerId, ws, Uri.parse(url).host, url: url);
            onConnected?.call(peerId, url);
            return ws;
          } catch (_) {
            continue;
          }
        }
        return null;
      } finally {
        _connecting.remove(peerId);
      }
    }();
  }

  /// Sends [data] to the device [peerId], at the first of [urls]
  /// (http://host:port) that answers, connecting first if needed. False when
  /// it can't be reached at any of them.
  Future<bool> send(String peerId, List<String> urls, Map<String, dynamic> data) async {
    final ws = await _socket(peerId, urls);
    if (ws == null) return false;
    try {
      ws.add(jsonEncode(data));
      return true;
    } catch (_) {
      _socks.remove(peerId);
      _opened.remove(ws);
      return false;
    }
  }

  bool connected(String peerId) => _socks[peerId]?.readyState == WebSocket.open;
}
