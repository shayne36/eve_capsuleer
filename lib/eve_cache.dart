import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum CacheMode { normal, preview, refresh, sync }

CacheMode get cacheMode =>
    Zone.current[CacheMode] as CacheMode? ?? CacheMode.normal;

T withCacheMode<T>(CacheMode mode, T Function() action) =>
    runZoned(action, zoneValues: {CacheMode: mode});

Future<void> Function() refreshNow(Future<void> Function() action) =>
    () => withCacheMode(CacheMode.refresh, action);

class CacheMiss implements Exception {
  const CacheMiss();
}

typedef CacheKey = ({int pilot, String key});
typedef CacheRow = Map<Object?, Object?>;

class EveCache {
  EveCache({DateTime Function()? clock}) : clock = clock ?? DateTime.now;
  final DateTime Function() clock;
  static final EveCache? device = Platform.isAndroid ? EveCache() : null;
  static const channel = MethodChannel('eve_capsuleer/cache');
  final _pending = <(CacheKey, CacheMode), Future<http.Response>>{};
  final _stale = <CacheKey, String>{};
  final offline = <int>{};
  final notice = ValueNotifier<String?>(null);
  final saved = <CacheKey, DateTime>{};
  // Only retain the most recently grouped inventory, regardless of pilot count.
  Object? preparedInventory;
  int _generation = 0;

  bool stale(int pilot, String key) =>
      offline.contains(pilot) || _stale.containsKey((pilot: pilot, key: key));

  bool staleCategory(int pilot, String category) =>
      offline.contains(pilot) ||
      _stale.entries.any((e) => e.key.pilot == pilot && e.value == category);

  void disconnected(int pilot, bool value) {
    if (value) {
      offline.add(pilot);
    } else {
      offline.remove(pilot);
    }
    _update();
  }

  void _update() {
    notice.value = offline.isNotEmpty
        ? 'Offline data · Refresh Home to reconnect'
        : _stale.isNotEmpty
        ? 'Using saved data · ${_stale.values.toSet().join(", ")}'
        : null;
  }

  static String hash(String key) => sha256.convert(utf8.encode(key)).toString();

  Future<CacheRow> read(int pilot, String key) async {
    try {
      return await channel.invokeMapMethod<Object?, Object?>('get', {
            'pilot': pilot,
            'key': hash(key),
          }) ??
          {};
    } catch (_) {
      return {};
    }
  }

  Future<void> write(
    int pilot,
    String key,
    String category,
    CacheRow previous,
    Uint8List bytes, {
    required DateTime expires,
    required DateTime server,
    int pages = 1,
  }) async {
    if (previous['generation'] == null) return;
    try {
      await channel.invokeMethod<void>('put', {
        'pilot': pilot,
        'key': hash(key),
        'category': category,
        'data': bytes,
        'saved': clock().millisecondsSinceEpoch,
        'expires': expires.millisecondsSinceEpoch,
        'server': server.millisecondsSinceEpoch,
        'pages': pages,
        'generation': previous['generation'],
      });
    } catch (_) {
      // Storage errors must never turn a successful EVE response into a failure.
    }
  }

  Future<List<CacheRow>> stats() async {
    final rows = await channel.invokeListMethod<dynamic>('stats', const {});
    return rows?.cast<CacheRow>() ?? [];
  }

  Future<void> clear({int? pilot, String? key}) async {
    preparedInventory = null;
    _generation++;
    _pending.clear();
    bool matches(CacheKey k) =>
        (pilot == null || k.pilot == pilot) && (key == null || k.key == key);
    saved.removeWhere((k, _) => matches(k));
    _stale.removeWhere((k, _) => matches(k));
    if (key == null) {
      if (pilot == null) {
        offline.clear();
      } else {
        offline.remove(pilot);
      }
    }
    _update();
    await channel.invokeMethod<void>('clear', {
      'pilot': ?pilot,
      if (key != null) 'key': hash(key),
    });
  }

  Future<void> discard(int pilot, [String? key]) async {
    try {
      await clear(pilot: pilot, key: key);
    } catch (_) {
      // Revocation still takes precedence when storage is unavailable.
    }
  }

  static (String, Duration) policy(String resource) =>
      switch (resource.split('/').first) {
        'assets' => ('Assets', const Duration(hours: 1)),
        'wallet' => ('Wallet', const Duration(minutes: 15)),
        'mail' => ('Mail headers', const Duration(minutes: 15)),
        'calendar' => ('Calendar', const Duration(minutes: 15)),
        'orders' ||
        'contracts' => ('Market and contracts', const Duration(minutes: 15)),
        'planets' => ('Planetary Industry', const Duration(minutes: 30)),
        'contacts' || 'standings' => ('Social', const Duration(hours: 1)),
        'industry' || 'mining' => ('Industry', const Duration(minutes: 15)),
        'fittings' => ('Fittings', const Duration(minutes: 15)),
        'skills' ||
        'skillqueue' => ('Skills and queue', const Duration(minutes: 5)),
        'image' => ('Images', const Duration(days: 7)),
        'directory' => ('Names and locations', const Duration(hours: 6)),
        'names' ||
        'static' ||
        'structure' => ('Names and locations', const Duration(days: 7)),
        _ => ('Character details', const Duration(minutes: 5)),
      };

  // Only explicit ESI and public data requests go through this path. Neither
  // authentication headers nor arbitrary response headers are serialized.
  Future<http.Response> request(
    int pilot,
    String key,
    Future<http.Response> Function() download, {
    bool only = false,
    bool binary = false,
  }) {
    if (only && cacheMode == CacheMode.sync) {
      return Future.error(const CacheMiss());
    }
    final mode = only ? CacheMode.preview : cacheMode;
    final id = (pilot: pilot, key: key);
    final pending = (id, mode);
    final running = _pending[pending];
    if (running != null) return running;
    final generation = _generation;
    return _pending[pending] = _fetch(id, mode, download, binary, generation)
        .whenComplete(() {
          if (generation == _generation) _pending.remove(pending);
        });
  }

  Future<http.Response> _fetch(
    CacheKey id,
    CacheMode mode,
    Future<http.Response> Function() download,
    bool binary,
    int generation,
  ) async {
    final (category, ttl) = policy(id.key.split('?').first);
    final old = await read(id.pilot, id.key);
    final bytes = old['data'] as Uint8List?;
    final now = clock();
    final preview = mode == CacheMode.preview;
    final sync = mode == CacheMode.sync;
    http.Response cached({bool fallback = false}) {
      if (bytes == null || generation != _generation) throw const CacheMiss();
      saved[id] = DateTime.fromMillisecondsSinceEpoch(old['saved'] as int);
      if (fallback && id.pilot != 0) {
        _stale[id] = category;
        _update();
      }
      return http.Response.bytes(
        bytes,
        200,
        headers: {'x-pages': '${old['pages'] ?? 1}'},
      );
    }

    if (preview) return cached();
    final until =
        old[mode == CacheMode.normal ? 'expires' : 'server'] as int? ?? 0;
    if (bytes != null &&
        until > now.millisecondsSinceEpoch &&
        !_stale.containsKey(id)) {
      return cached();
    }
    final http.Response response;
    try {
      response = await download();
    } on TimeoutException {
      if (bytes != null && !sync) return cached(fallback: true);
      rethrow;
    } on IOException {
      if (bytes != null && !sync) return cached(fallback: true);
      rethrow;
    } on http.ClientException {
      if (bytes != null && !sync) return cached(fallback: true);
      rethrow;
    }
    if (generation != _generation) return response;
    if (response.statusCode == 429 || response.statusCode >= 500) {
      if (bytes != null && !sync) return cached(fallback: true);
    }
    if (response.statusCode != 200) {
      if (id.pilot != 0 && response.statusCode == 401) {
        await discard(id.pilot);
      } else if ([403, 404].contains(response.statusCode) && bytes != null) {
        await discard(id.pilot, id.key);
      }
      return response;
    }
    final savedAt = clock();
    final headers = response.headers.map(
      (key, value) => MapEntry(key.toLowerCase(), value),
    );
    final server = serverExpiry(headers, savedAt);
    final expiry = savedAt.add(ttl);
    final control = headers['cache-control']?.toLowerCase() ?? '';
    if (!binary) {
      // A broken proxy or error page must not replace the last usable data.
      try {
        jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        if (bytes != null && !sync) return cached(fallback: true);
        rethrow;
      }
    }
    if (control.contains('no-store')) {
      if (bytes != null) await discard(id.pilot, id.key);
    } else {
      await write(
        id.pilot,
        id.key,
        category,
        old,
        response.bodyBytes,
        expires: control.contains('no-cache')
            ? savedAt
            : server.isAfter(expiry)
            ? server
            : expiry,
        server: server,
        pages: int.tryParse(headers['x-pages'] ?? '') ?? 1,
      );
    }
    if (generation == _generation) {
      saved[id] = savedAt;
      _stale.remove(id);
      _update();
    }
    return response;
  }

  static DateTime serverExpiry(Map<String, String> headers, DateTime now) {
    final control = headers['cache-control']?.toLowerCase() ?? '';
    if (control.contains('no-cache') || control.contains('no-store')) {
      return now;
    }
    final seconds = int.tryParse(
      RegExp(r'\bmax-age\s*=\s*(\d+)').firstMatch(control)?.group(1) ?? '',
    );
    if (seconds != null) {
      final age = int.tryParse(headers['age'] ?? '') ?? 0;
      return now.add(Duration(seconds: (seconds - age).clamp(0, 604800)));
    }
    final expires = headers['expires'];
    if (expires == null) return now;
    try {
      return HttpDate.parse(expires);
    } on FormatException {
      return now;
    } on HttpException {
      return now;
    }
  }
}
