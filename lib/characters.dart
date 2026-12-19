import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'eve_sso.dart';

typedef Pilot = ({int id, String name});

// The first entry is the active character. Only refresh tokens go to disk.
class CharacterRoster extends ChangeNotifier {
  CharacterRoster(this.sso, this.esi);
  final EveSso sso;
  final Esi esi;
  static const _vault = FlutterSecureStorage();
  String get _key => 'eve.characters.v1.${sso.clientId}';
  List<({Pilot pilot, String token})> _entries = [];
  Session? _session;
  Iterable<Pilot> get pilots => _entries.map((e) => e.pilot);
  Pilot? get active => pilots.firstOrNull;
  bool get configured => sso.clientId.isNotEmpty;
  bool busy = false;
  bool ready = false;
  String? error;
  SkillSheet? sheet;
  Future<List<Training>?>? training;
  int? get points => sheet?.total;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on SignInFailure catch (failure) {
      error = failure.message;
    } catch (e) {
      // Never show raw browser URLs, tokens or server responses.
      error = !ready
          ? 'Could not open secure storage. Please retry.'
          : e is PlatformException
          ? 'Could not update secure storage on this device. Please retry.'
          : 'Could not update the character list. Please retry.';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> load() => _run(() async {
    final data = configured ? await _vault.read(key: _key) : null;
    if (data != null) {
      _entries = [
        for (final row in jsonDecode(data) as List)
          (
            pilot: (id: row['id'] as int, name: row['name'] as String),
            token: row['refresh'] as String,
          ),
      ];
    }
    ready = true;
    if (active != null) await _fetch();
  });

  Future<void> _save(List<({Pilot pilot, String token})> entries) async {
    if (entries.isEmpty) {
      await _vault.delete(key: _key);
    } else {
      await _vault.write(
        key: _key,
        value: jsonEncode([
          for (final e in entries)
            {'id': e.pilot.id, 'name': e.pilot.name, 'refresh': e.token},
        ]),
      );
    }
    if (entries.firstOrNull?.pilot.id != active?.id) {
      _session = null;
      sheet = null;
      training = null;
    }
    _entries = entries;
  }

  Future<void> _remember(Session session) async {
    await _save([
      (pilot: (id: session.id, name: session.name), token: session.refresh),
      ..._entries.where((e) => e.pilot.id != session.id),
    ]);
    _session = session;
  }

  Future<void> add() => _signIn();

  Future<void> reconnect() => _signIn(expected: active);

  Future<void> _signIn({Pilot? expected}) => _run(() async {
    if (!ready || !configured) return;
    final session = await sso.login();
    if (expected != null && session.id != expected.id) {
      throw SignInFailure(
        'Select ${expected.name} in EVE to reconnect this character.',
      );
    }
    await _remember(session);
    await _fetch();
  });

  Future<void> select(int id) => _run(() async {
    await _save([
      _entries.firstWhere((e) => e.pilot.id == id),
      ..._entries.where((e) => e.pilot.id != id),
    ]);
    await _fetch();
  });

  Future<void> remove(int id) => _run(() async {
    final wasActive = id == active?.id;
    await _save(_entries.where((e) => e.pilot.id != id).toList());
    if (wasActive && active != null) await _fetch();
  });

  Future<void> reload() => _run(_fetch);

  Future<void> _fetch() async {
    sheet = null;
    training = null;
    final entry = _entries.first;
    if (_session == null ||
        !_session!.expiry.isAfter(
          DateTime.now().add(const Duration(minutes: 1)),
        )) {
      await _remember(await sso.refresh(entry.pilot.id, entry.token));
    }
    final session = _session!;
    if (session.queueAccess) training = _loadQueue(session);
    try {
      sheet = await esi.skills(session);
    } catch (_) {
      _session = null;
      error = 'Could not load skill points. Please retry.';
    }
  }

  Future<List<Training>?> _loadQueue(Session session) async {
    try {
      return await esi.queue(session);
    } catch (_) {
      // A queue outage should leave the character's skill sheet available.
      return null;
    }
  }
}
