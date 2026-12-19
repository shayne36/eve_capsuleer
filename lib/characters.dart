import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'eve_sso.dart';

typedef Pilot = ({int id, String name});
typedef PilotSummary = ({
  Future<SkillSheet?> sheet,
  Future<List<Training>?>? queue,
  Future<HomeDetails>? details,
});

// The first entry is the active character. Only refresh tokens go to disk.
class CharacterRoster extends ChangeNotifier {
  CharacterRoster(this.sso, this.esi);
  final EveSso sso;
  final Esi esi;
  static const _vault = FlutterSecureStorage();
  String get _key => 'eve.characters.v1.${sso.clientId}';
  List<({Pilot pilot, String token})> _entries = [];
  final _sessions = <int, Session>{};
  final summaries = <int, PilotSummary>{};
  final lastUpdated = <int, DateTime>{};
  final corporations = <int, Future<Corporation?>>{};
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
    if (active != null) await _fetchAll();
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
      sheet = null;
      training = null;
    }
    _entries = entries;
    final ids = pilots.map((p) => p.id).toSet();
    _sessions.removeWhere((id, _) => !ids.contains(id));
    summaries.removeWhere((id, _) => !ids.contains(id));
    lastUpdated.removeWhere((id, _) => !ids.contains(id));
    corporations.removeWhere((id, _) => !ids.contains(id));
  }

  Future<void> _remember(Session session) async {
    await _save([
      (pilot: (id: session.id, name: session.name), token: session.refresh),
      ..._entries.where((e) => e.pilot.id != session.id),
    ]);
    _sessions[session.id] = session;
  }

  Future<void> add() => _signIn();

  Future<void> reconnect() => _signIn(expected: active);
  Future<void> reconnectPilot(Pilot pilot) => _signIn(expected: pilot);
  Future<void> connectHome(Pilot pilot) =>
      _signIn(expected: pilot, homeDetails: true);

  bool hasWallet(Pilot pilot) => _sessions[pilot.id]?.walletAccess == true;
  bool hasAssets(Pilot pilot) => _sessions[pilot.id]?.assetsAccess == true;
  bool hasStructures(Pilot pilot) =>
      _sessions[pilot.id]?.structuresAccess == true;
  Future<void> connectStructures(Pilot pilot) =>
      _signIn(expected: pilot, assets: true, structures: true);
  final _knownSystems = <int, Map<int, int>>{};

  Future<String?> structureName(Pilot pilot, int id) async {
    if (active?.id != pilot.id || !hasStructures(pilot) || !hasAssets(pilot)) {
      throw const SignInFailure('Sign in to resolve locations.');
    }
    final info = await esi.structureInfo(await _validSession(pilot), id);
    final system = info?.system;
    if (system != null && active?.id == pilot.id) {
      (_knownSystems[pilot.id] ??= {})[id] = system;
    }
    return info?.name;
  }

  Future<Map<int, String>> lastKnownSystems(Pilot pilot, Set<int> ids) async {
    if (active?.id != pilot.id || !hasAssets(pilot) || ids.isEmpty) {
      return {};
    }
    final known = hasStructures(pilot)
        ? _knownSystems[pilot.id] ?? <int, int>{}
        : <int, int>{};
    Map<int, int> directory = {};
    if (ids.any((id) => !known.containsKey(id))) {
      try {
        directory = await esi.publicStructureSystems();
      } catch (_) {
        // Offline directory lookups must not hide systems previously returned by EVE.
      }
    }
    final systems = <int, int>{};
    for (final id in ids) {
      final system = known[id] ?? directory[id];
      if (system != null) systems[id] = system;
    }
    if (systems.isEmpty) return {};
    final names = await esi.skillNames(systems.values);
    return {
      for (final entry in systems.entries)
        if (names[entry.value] != null) entry.key: names[entry.value]!,
    };
  }

  Future<void> connectAssets(Pilot pilot) =>
      _signIn(expected: pilot, assets: true);

  Future<List<Asset>> readAssets(
    Pilot pilot, {
    bool Function(int, int)? onPage,
  }) async {
    if (active?.id != pilot.id || !hasAssets(pilot)) {
      throw const SignInFailure('Sign in to view this inventory.');
    }
    return esi.assets(await _validSession(pilot), onPage: onPage);
  }

  bool hasHome(Pilot pilot) => _sessions[pilot.id]?.homeAccess == true;
  Future<void> connectWallet(Pilot pilot) =>
      _signIn(expected: pilot, wallet: true);

  Future<Session> walletSession(Pilot pilot) async {
    if (active?.id != pilot.id || !hasWallet(pilot)) {
      throw const SignInFailure('Sign in to access this wallet.');
    }
    return _validSession(pilot);
  }

  bool authorizedFor(Pilot pilot, CorpReport report) =>
      _sessions[pilot.id]?.reports.contains(report) ?? false;

  Future<void> authorizeReport(Pilot pilot, CorpReport report) =>
      _signIn(expected: pilot, report: report);

  Future<List<ReportRow>> readReport(
    Pilot pilot,
    int corporation,
    CorpReport report,
  ) async {
    if (busy) {
      throw const SignInFailure('Wait for the character refresh to finish.');
    }
    final cached = _sessions[pilot.id];
    if (cached == null ||
        !cached.reports.contains(report) ||
        (await corporations[pilot.id])?.id != corporation) {
      throw const SignInFailure(
        'Refresh your characters and check corporation access.',
      );
    }
    return esi.corporationReport(
      await _validSession(pilot),
      corporation,
      report,
    );
  }

  Future<Session> _validSession(Pilot pilot) async {
    final cached = _sessions[pilot.id];
    if (cached == null || busy) {
      throw const SignInFailure('Pilot unavailable. Please retry.');
    }
    if (!cached.expiry.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      await _run(() async {
        final entry = _entries.firstWhere((e) => e.pilot.id == pilot.id);
        await _renewSaved(await sso.refresh(pilot.id, entry.token));
      });
      if (error != null) throw SignInFailure(error!);
    }
    final session = _sessions[pilot.id];
    if (session == null || busy) {
      throw const SignInFailure('Pilot unavailable. Please retry.');
    }
    return session;
  }

  Future<void> _signIn({
    Pilot? expected,
    bool homeDetails = false,
    bool wallet = false,
    bool assets = false,
    bool structures = false,
    CorpReport? report,
  }) => _run(() async {
    if (!ready || !configured) return;
    final previous = _sessions[expected?.id];
    final session = await sso.login(
      homeDetails: homeDetails || previous?.homeAccess == true,
      wallet: wallet || previous?.walletAccess == true,
      assets: assets || previous?.assetsAccess == true,
      structures: structures || previous?.structuresAccess == true,
      reports: {...?previous?.reports, ?report},
    );
    if (expected != null && session.id != expected.id) {
      throw SignInFailure(
        'Select ${expected.name} in EVE to reconnect this character.',
      );
    }
    if (expected != null && session.id != active?.id) {
      await _renewSaved(session);
      _summarize(session);
    } else {
      await _remember(session);
      await _fetch();
    }
  });

  Future<void> _renewSaved(Session session) async {
    await _save([
      for (final row in _entries)
        if (row.pilot.id == session.id)
          (pilot: (id: session.id, name: session.name), token: session.refresh)
        else
          row,
    ]);
    _sessions[session.id] = session;
  }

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
    _knownSystems.remove(id);
    if (wasActive && active != null) await _fetch();
  });

  Future<void> reload() => _run(_fetch);
  Future<void> refreshHome() => _run(_fetchAll);

  Future<void> _fetchAll() async {
    if (active == null) return;
    for (final pilot in pilots) {
      corporations[pilot.id] = esi.corporation(pilot.id);
    }
    try {
      await _fetch();
    } on SignInFailure catch (failure) {
      error = failure.message;
    }
    // Persist token rotations serially without promoting another pilot.
    for (final entry in _entries.skip(1).toList()) {
      if (_disposed) return;
      final id = entry.pilot.id;
      try {
        var session = _sessions[id];
        if (session == null ||
            !session.expiry.isAfter(
              DateTime.now().add(const Duration(minutes: 1)),
            )) {
          session = await sso.refresh(id, entry.token);
          await _renewSaved(session);
        }
        _summarize(session);
      } on SignInFailure {
        summaries.remove(id);
        _sessions.remove(id);
      }
    }
  }

  PilotSummary _summarize(Session session) {
    corporations.putIfAbsent(session.id, () => esi.corporation(session.id));
    return summaries[session.id] = (
      sheet: _loadSheet(session),
      queue: session.queueAccess ? _loadQueue(session) : null,
      details: session.walletAccess ? esi.homeDetails(session) : null,
    );
  }

  Future<SkillSheet?> _loadSheet(Session session) async {
    try {
      final sheet = await esi.skills(session);
      if (_sessions[session.id] == session) {
        lastUpdated[session.id] = DateTime.now();
      }
      return sheet;
    } catch (_) {
      return null;
    }
  }

  Future<void> _fetch() async {
    sheet = null;
    training = null;
    final entry = _entries.first;
    summaries.remove(entry.pilot.id);
    final cached = _sessions[entry.pilot.id];
    if (cached == null ||
        !cached.expiry.isAfter(
          DateTime.now().add(const Duration(minutes: 1)),
        )) {
      await _remember(await sso.refresh(entry.pilot.id, entry.token));
    }
    final session = _sessions[entry.pilot.id]!;
    final summary = _summarize(session);
    training = summary.queue;
    sheet = await summary.sheet;
    if (sheet == null) {
      _sessions.remove(session.id);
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
