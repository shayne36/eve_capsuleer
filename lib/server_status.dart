import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'eve_cache.dart';

class Population {
  Population(Map<String, dynamic> json)
    : players = json['players'] as int,
      vip = json['vip'] as bool,
      version = json['server_version'] as String,
      started = DateTime.parse(json['start_time'] as String).toUtc() {
    if (players < 0 || version.isEmpty) throw const FormatException();
  }
  final int players;
  final bool vip;
  final String version;
  final DateTime started;
}

enum ServiceState {
  online('Online'),
  restricted('VIP only'),
  degraded('Degraded'),
  partial('Partial outage'),
  outage('Outage'),
  maintenance('Maintenance'),
  unknown('Unavailable'),
  checking('Checking…');

  const ServiceState(this.label);
  final String label;

  static ServiceState parse(String? value) => switch (value) {
    'operational' => online,
    'degraded_performance' => degraded,
    'partial_outage' => partial,
    'major_outage' => outage,
    'under_maintenance' => maintenance,
    _ => unknown,
  };
}

class ServiceReport {
  ServiceReport(Map<String, dynamic> json) {
    final rows = (json['components'] as List).cast<Map<String, dynamic>>();
    // The status page also covers other games and third-party services.
    final group = rows
        .where((r) => r['name'] == 'Tranquility' && r['group'] == true)
        .firstOrNull?['id'];
    for (final row in rows) {
      final state = ServiceState.parse(row['status'] as String?);
      if (row['name'] == 'EVE Swagger Interface (ESI)') esi = state;
      if (group == null || row['group_id'] != group) continue;
      if (row['name'] == 'Game Server') game = state;
      if (row['name'] == 'Login') login = state;
    }
    if ([game, login, esi].every((s) => s == ServiceState.unknown)) {
      throw const FormatException();
    }
  }
  ServiceState game = ServiceState.unknown,
      login = ServiceState.unknown,
      esi = ServiceState.unknown;
}

// Keep a short-lived, public snapshot in memory. An expired count must never
// look live when either the phone or the status service is offline.
class _Source<T> {
  _Source(this.uri, this.parse, this.headers);
  final Uri uri;
  final T Function(Map<String, dynamic>) parse;
  final Map<String, String> headers;
  T? value;
  DateTime? checked, expires;
  bool failed = false;
  bool fresh(DateTime now) =>
      !failed &&
      checked != null &&
      now.difference(checked!) < const Duration(seconds: 90);

  Future<void> read(http.Client client, DateTime Function() clock) async {
    if (expires?.isAfter(clock()) == true) return;
    try {
      final response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      final responseHeaders = response.headers.map(
        (key, value) => MapEntry(key.toLowerCase(), value),
      );
      if (response.statusCode != 200) {
        final retry = int.tryParse(responseHeaders['retry-after'] ?? '');
        if (retry != null && retry > 0) {
          expires = clock().add(Duration(seconds: retry.clamp(1, 86400)));
        }
        throw const FormatException();
      }
      final data = parse(jsonDecode(utf8.decode(response.bodyBytes)));
      final now = clock();
      expires = EveCache.serverExpiry(responseHeaders, now);
      checked = now;
      value = data;
      failed = false;
    } catch (_) {
      failed = true;
    }
  }
}

class ServerStatus extends ChangeNotifier {
  ServerStatus(
    this.client, {
    required String userAgent,
    required String compatibilityDate,
    this.clock = DateTime.now,
  }) : _population = _Source(
         Uri.https('esi.evetech.net', '/status'),
         Population.new,
         {'User-Agent': userAgent, 'X-Compatibility-Date': compatibilityDate},
       ),
       _services = _Source(
         Uri.https('status.eveonline.com', '/api/v2/components.json'),
         ServiceReport.new,
         {'User-Agent': userAgent},
       );
  final http.Client client;
  final DateTime Function() clock;
  final _Source<Population> _population;
  final _Source<ServiceReport> _services;
  DateTime? lastAttempt;
  Future<void>? _pending;
  bool get loading => _pending != null;
  Population? get lastCount => _population.value;
  DateTime? get countedAt => _population.checked;
  DateTime? get reportedAt => _services.checked;
  Population? get population => _population.fresh(clock()) ? lastCount : null;
  ServiceReport? get services =>
      _services.fresh(clock()) ? _services.value : null;

  ServiceState get state {
    final game = services?.game ?? ServiceState.unknown;
    if (game != ServiceState.unknown && game != ServiceState.online) {
      return game;
    }
    if (population?.vip == true) return ServiceState.restricted;
    if (population != null || game == ServiceState.online) {
      return ServiceState.online;
    }
    if (lastAttempt == null || (loading && lastCount == null)) {
      return ServiceState.checking;
    }
    return ServiceState.unknown;
  }

  Future<void> refresh() {
    final pending = _pending;
    if (pending != null) return pending;
    lastAttempt = clock();
    _pending = _readBoth().whenComplete(() {
      _pending = null;
      notifyListeners();
    });
    notifyListeners();
    return _pending!;
  }

  Future<void> _readBoth() async {
    await (
      _population.read(client, clock).then((_) => notifyListeners()),
      _services.read(client, clock).then((_) => notifyListeners()),
    ).wait;
  }
}
