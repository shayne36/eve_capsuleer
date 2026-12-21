import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'calendar_data.dart';
import 'contract.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'fitting_data.dart';
import 'industry_data.dart';
import 'jump_bridges.dart';
import 'mail_data.dart';
import 'planetary_data.dart';
import 'social_data.dart';

typedef Pilot = ({int id, String name});
typedef Implant = ({int type, String name});
typedef NamedClones = ({
  CloneSheet sheet,
  Map<int, String> places,
  Map<int, String> implants,
});
typedef PilotRequests = ({
  Future<PilotAttributes?> attributes,
  Future<JumpFatigue?>? fatigue,
  Future<List<Implant>?>? implants,
  Future<NamedClones?>? clones,
});
typedef PilotSummary = ({
  Future<PilotAttributes?>? attributes,
  Future<SkillSheet?> sheet,
  Future<List<Training>?>? queue,
  Future<HomeDetails>? details,
});

// The first entry is the active character. Access tokens stay in memory.
class CharacterRoster extends ChangeNotifier {
  CharacterRoster(this.sso, this.esi);
  final EveSso sso;
  final Esi esi;
  static const _vault = FlutterSecureStorage();
  String get _key => 'eve.characters.v1.${sso.clientId}';
  List<({Pilot pilot, String token})> _entries = [];
  final _sessions = <int, Session>{};
  final summaries = <int, PilotSummary>{};
  final jumpFatigue = <int, Future<JumpFatigue?>>{};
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

  Future<void> load({bool queuesOnly = false, Future<void>? beforeRead}) =>
      _run(() async {
        if (beforeRead != null) await beforeRead;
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
        if (!queuesOnly && active != null) {
          await _preview();
          await _fetchAll();
        }
      });

  // A saved permission list only enables local reads. Offline sessions never
  // contain a bearer or refresh token, or authorize corporation reports.
  String get _permissionKey => 'access/${sso.clientId}';
  Future<void> _accept(Session session) async {
    _sessions[session.id] = session;
    final cache = esi.cache;
    if (cache == null) return;
    cache.disconnected(session.id, false);
    final grants = Uint8List.fromList(
      utf8.encode(
        jsonEncode([
          if (session.homeAccess) 'home',
          if (session.queueAccess) 'queue',
          if (session.walletAccess) 'wallet',
          if (session.assetsAccess) 'assets',
          if (session.structuresAccess) 'structures',
          for (final access in session.pilotAccess) access.scope,
        ]),
      ),
    );
    final prior = await cache.read(session.id, _permissionKey);
    final then = cache.clock().add(const Duration(days: 30));
    await cache.write(
      session.id,
      _permissionKey,
      'Pilot access',
      prior,
      grants,
      expires: then,
      server: then,
    );
  }

  Future<Session?> _local(Pilot pilot) async {
    final cache = esi.cache;
    if (cache == null) return null;
    try {
      final row = await cache.read(pilot.id, _permissionKey);
      if ((row['expires'] as int? ?? 0) <=
          cache.clock().millisecondsSinceEpoch) {
        return null;
      }
      final grants = (jsonDecode(utf8.decode(row['data'] as Uint8List)) as List)
          .toSet();
      return (
        id: pilot.id,
        name: pilot.name,
        access: '',
        refresh: '',
        expiry: DateTime.fromMillisecondsSinceEpoch(0),
        queueAccess: grants.contains('queue'),
        homeAccess: grants.contains('home'),
        walletAccess: grants.contains('wallet'),
        assetsAccess: grants.contains('assets'),
        structuresAccess: grants.contains('structures'),
        pilotAccess: {
          for (final a in PilotAccess.values)
            if (grants.contains(a.scope)) a,
        },
        reports: <CorpReport>{},
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _preview() async {
    if (esi.cache == null) return;
    await withCacheMode(
      CacheMode.preview,
      () => Future.wait(
        pilots.map((pilot) async {
          final session = await _local(pilot);
          if (session == null || _disposed) return;
          _sessions[pilot.id] = session;
          final summary = _summarize(session);
          if (pilot == active) {
            training = summary.queue;
            sheet = await summary.sheet;
          }
        }),
      ),
    );
  }

  Future<void> clearCache() async {
    if (busy) return;
    await esi.cache?.clear();
    esi.clearMemory();
    _knownSystems.clear();
    planetReports.clear();
    calendars.clear();
    for (final session
        in _sessions.values.where((s) => s.access.isEmpty).toList()) {
      _forget(session.id);
    }
    if (!_disposed) notifyListeners();
  }

  void _forget(int id) {
    _sessions.remove(id);
    summaries.remove(id);
    planetReports.remove(id);
    calendars.remove(id);
    jumpFatigue.remove(id);
    _knownSystems.remove(id);
    lastUpdated.remove(id);
    if (id == active?.id) {
      sheet = null;
      training = null;
    }
  }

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
    jumpFatigue.removeWhere((id, _) => !ids.contains(id));
    lastUpdated.removeWhere((id, _) => !ids.contains(id));
    corporations.removeWhere((id, _) => !ids.contains(id));
    planetReports.removeWhere((id, _) => !ids.contains(id));
    calendars.removeWhere((id, _) => !ids.contains(id));
    mailRevision.removeWhere((id, _) => !ids.contains(id));
  }

  Future<void> _remember(Session session) async {
    await _save([
      (pilot: (id: session.id, name: session.name), token: session.refresh),
      ..._entries.where((e) => e.pilot.id != session.id),
    ]);
    await _accept(session);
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

  bool _hasLocations(Pilot pilot) =>
      hasAssets(pilot) ||
      canRead(pilot, PilotAccess.clones) ||
      canRead(pilot, PilotAccess.orders) ||
      canRead(pilot, PilotAccess.jobs) ||
      canRead(pilot, PilotAccess.contracts);

  Future<String?> structureName(Pilot pilot, int id) async {
    if (active?.id != pilot.id ||
        !hasStructures(pilot) ||
        !_hasLocations(pilot)) {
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
    if (active?.id != pilot.id || !_hasLocations(pilot) || ids.isEmpty) {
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

  bool canRead(Pilot pilot, PilotAccess access) =>
      _sessions[pilot.id]?.pilotAccess.contains(access) ?? false;

  Future<void> connectPilotSheet(Pilot pilot, Set<PilotAccess> access) =>
      _signIn(expected: pilot, pilotAccess: access);

  Future<void> connectIndustry(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: PilotAccess.industry);

  Future<void> connectSocial(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: PilotAccess.social);

  Future<SocialReport> social(Pilot pilot, PilotAccess access) async {
    void check() {
      if (_disposed || active?.id != pilot.id || !canRead(pilot, access)) {
        throw const SignInFailure(
          'Sign in to view this pilot’s social records.',
        );
      }
    }

    check();
    final session = await _validSession(pilot);
    final result = await switch (access) {
      PilotAccess.contacts => esi.contacts(session),
      PilotAccess.standings => esi.standings(session),
      _ => throw ArgumentError.value(access),
    };
    check();
    return result;
  }

  final planetReports = <int, PlanetaryReport>{};

  Future<void> connectFittings(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.fittings});

  Future<({List<ShipFit> fits, Map<int, String> names})> fittings(
    Pilot pilot,
  ) async {
    void check() {
      if (_disposed ||
          active?.id != pilot.id ||
          !canRead(pilot, PilotAccess.fittings)) {
        throw const SignInFailure('Sign in to read this pilot’s fittings.');
      }
    }

    check();
    final fits = await esi.fittings(await _validSession(pilot));
    check();
    final names = await esi.availableNames(
      fits.expand((fit) => fit.types).toSet(),
    );
    check();
    fits.sort((a, b) {
      final hull = (names[a.hull] ?? '').compareTo(names[b.hull] ?? '');
      return hull != 0
          ? hull
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return (fits: fits, names: names);
  }

  final calendars = <int, List<CalendarEvent>>{};
  Future<void> connectCalendar(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.calendar});

  void _checkCalendar(Pilot pilot) {
    if (_disposed ||
        active?.id != pilot.id ||
        !canRead(pilot, PilotAccess.calendar)) {
      throw const SignInFailure('Sign in to read this pilot’s calendar.');
    }
  }

  Future<List<CalendarEvent>> calendar(Pilot pilot) async {
    _checkCalendar(pilot);
    final events = await esi.calendar(await _validSession(pilot));
    _checkCalendar(pilot);
    return calendars[pilot.id] = events;
  }

  Future<CalendarDetail> calendarDetail(Pilot pilot, int id) async {
    _checkCalendar(pilot);
    final detail = await esi.calendarDetail(await _validSession(pilot), id);
    _checkCalendar(pilot);
    return detail;
  }

  final mailRevision = <int, int>{};
  Future<void> connectMail(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.mail});

  void _checkMail(Pilot pilot) {
    if (_disposed ||
        active?.id != pilot.id ||
        !canRead(pilot, PilotAccess.mail)) {
      throw const SignInFailure('Sign in to read this pilot’s mail.');
    }
  }

  Future<MailFolders> mailFolders(Pilot pilot) async {
    _checkMail(pilot);
    final folders = await esi.mailFolders(await _validSession(pilot));
    _checkMail(pilot);
    return folders;
  }

  Future<MailPage> mailHeaders(Pilot pilot, {int? label, int? before}) async {
    _checkMail(pilot);
    final page = await esi.mailHeaders(
      await _validSession(pilot),
      label: label,
      before: before,
    );
    _checkMail(pilot);
    return page;
  }

  Future<Map<int, String>> mailNames(Iterable<MailHeader> rows) =>
      esi.availableNames({for (final header in rows) ?header.sender});

  Future<({MailMessage message, Map<int, String> names})> mailMessage(
    Pilot pilot,
    MailHeader header,
  ) async {
    _checkMail(pilot);
    final session = await _validSession(pilot);
    final message = await esi.mailMessage(session, header);
    final names = await esi.availableNames({
      ?header.sender,
      for (final contact in message.recipients)
        if (contact.kind != 'mailing_list') contact.id,
    });
    final lists = message.recipients.any((c) => c.kind == 'mailing_list')
        ? await _optional(() => esi.mailingLists(session))
        : null;
    _checkMail(pilot);
    return (message: message, names: {...names, ...?lists});
  }

  Future<void> connectPlanets(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.planets});

  Future<PlanetaryReport> planetary(Pilot pilot) async {
    if (active?.id != pilot.id || !canRead(pilot, PilotAccess.planets)) {
      throw const SignInFailure('Sign in to view this pilot’s colonies.');
    }
    final session = await _validSession(pilot);
    final report = await esi.planetary(session);
    if (_disposed || active?.id != pilot.id || _sessions[pilot.id] != session) {
      throw const SignInFailure('The active pilot changed.');
    }
    return planetReports[pilot.id] = report;
  }

  Future<Session> _industrySession(Pilot pilot, PilotAccess access) async {
    if (active?.id != pilot.id || !canRead(pilot, access)) {
      throw const SignInFailure(
        'Sign in to view this pilot’s industry records.',
      );
    }
    return _validSession(pilot);
  }

  Future<({List<IndustryJob> rows, Map<int, String> names})> industryJobs(
    Pilot pilot,
  ) async {
    final rows = await esi.industryJobs(
      await _industrySession(pilot, PilotAccess.jobs),
    );
    final names = await _labels({
      for (final row in rows) ...[row.blueprint, ?row.product],
    });
    return (rows: rows, names: names);
  }

  Future<({List<MiningEntry> rows, Map<int, String> names})> miningLedger(
    Pilot pilot,
  ) async {
    final rows = await esi.miningLedger(
      await _industrySession(pilot, PilotAccess.mining),
    );
    final names = await _labels({
      for (final row in rows) ...[row.type, row.system],
    });
    return (rows: rows, names: names);
  }

  Future<void> connectContracts(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.contracts});

  Future<Session> _contractSession(Pilot pilot) async {
    if (active?.id != pilot.id || !canRead(pilot, PilotAccess.contracts)) {
      throw const SignInFailure('Sign in to view this pilot’s contracts.');
    }
    return _validSession(pilot);
  }

  Future<List<EveContract>> contracts(Pilot pilot) async =>
      esi.contracts(await _contractSession(pilot));

  Future<List<({ContractItem item, String name})>> contractItems(
    Pilot pilot,
    int id,
  ) async {
    final items = await esi.contractItems(await _contractSession(pilot), id);
    final names = await _labels(items.map((item) => item.type));
    return [
      for (final item in items)
        (item: item, name: names[item.type] ?? 'Item #${item.type}'),
    ];
  }

  Future<Map<int, String>> contractParties(List<EveContract> rows) =>
      _labels(rows.expand((row) => row.parties).toSet());

  Future<void> connectOrders(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.orders});

  Future<List<MarketOrder>> marketOrders(Pilot pilot) async {
    if (active?.id != pilot.id || !canRead(pilot, PilotAccess.orders)) {
      throw const SignInFailure('Sign in to view this pilot’s market orders.');
    }
    return esi.orders(await _validSession(pilot));
  }

  Future<Map<int, String>> marketLocations(
    Pilot pilot,
    List<MarketOrder> orders,
  ) => locationLabels(
    pilot,
    orders.where((row) => row.region != 19000001).map((row) => row.location),
  );

  Future<Map<int, String>> locationLabels(Pilot pilot, Iterable<int> ids) {
    final locations = <EveLocation>{};
    for (final id in ids) {
      // CCP's ID ranges distinguish NPC stations and outposts from spawned structures.
      if (id >= 60000000 && id < 64000000) {
        locations.add((id: id, structure: false));
      } else if (id >= 1000000000000) {
        locations.add((id: id, structure: true));
      }
    }
    return _locationNames(pilot, locations);
  }

  Future<Map<int, String>> marketItems(List<MarketOrder> orders) =>
      _labels(orders.map((order) => order.type));

  Future<T?> _optional<T>(Future<T> Function() request) async {
    try {
      return await request();
    } catch (_) {
      return null;
    }
  }

  Future<Map<int, String>> _labels(Iterable<int> ids) async {
    if (ids.isEmpty) return {};
    return await _optional(() => esi.skillNames(ids)) ?? {};
  }

  Future<NamedClones> _namedClones(Pilot pilot, Session session) async {
    final sheet = await esi.clones(session);
    final locations = {
      ?sheet.home,
      for (final clone in sheet.clones) clone.location,
    };
    final places = await _locationNames(pilot, locations);
    final implants = await _labels(sheet.clones.expand((c) => c.implants));
    return (sheet: sheet, places: places, implants: implants);
  }

  Future<Map<int, String>> _locationNames(
    Pilot pilot,
    Set<EveLocation> locations,
  ) async {
    final places = <int, String>{};
    final stations = locations.where((l) => !l.structure).map((l) => l.id);
    final labels = await _labels(stations);
    for (final id in stations) {
      places[id] = labels[id] ?? 'Station #$id';
    }
    final missing = <int>{};
    for (final place in locations.where((l) => l.structure)) {
      final id = place.id;
      if (active?.id != pilot.id) break;
      final name = hasStructures(pilot)
          ? await _optional(() => structureName(pilot, id))
          : null;
      if (name == null) missing.add(id);
      places[id] = name ?? 'Location #$id';
    }
    final systems = await _optional(() => lastKnownSystems(pilot, missing));
    systems?.forEach(
      (id, name) => places[id] = '$name · Last known system · #$id',
    );
    return places;
  }

  Future<PilotRequests> pilotSheet(Pilot pilot, {bool refresh = false}) async {
    if (active?.id != pilot.id) {
      throw const SignInFailure('Select this pilot first.');
    }
    final session = await _validSession(pilot);
    if (active?.id != pilot.id) {
      throw const SignInFailure('The active pilot changed.');
    }
    if (session.pilotAccess.contains(PilotAccess.fatigue) &&
        (refresh || !jumpFatigue.containsKey(pilot.id))) {
      jumpFatigue[pilot.id] = _optional(() => esi.fatigue(session));
      notifyListeners();
    }
    return (
      attributes: _optional(() => esi.attributes(session)),
      fatigue: session.pilotAccess.contains(PilotAccess.fatigue)
          ? jumpFatigue[pilot.id]
          : null,
      clones: session.pilotAccess.contains(PilotAccess.clones)
          ? _optional(() => _namedClones(pilot, session))
          : null,
      implants: session.pilotAccess.contains(PilotAccess.implants)
          ? _optional(() async {
              final ids = await esi.implants(session);
              final names = await _labels(ids);
              return [
                for (final id in ids)
                  (type: id, name: names[id] ?? 'Implant #$id'),
              ];
            })
          : null,
    );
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
  Future<int> currentSystem(Pilot pilot) async {
    if (_disposed || active?.id != pilot.id || !hasHome(pilot)) {
      throw const SignInFailure('Pilot location unavailable.');
    }
    final system = await esi.currentSystem(await _validSession(pilot));
    if (_disposed || active?.id != pilot.id) throw StateError('Pilot changed');
    return system;
  }

  Future<void> connectWaypoints(Pilot pilot) =>
      _signIn(expected: pilot, pilotAccess: {PilotAccess.waypoint});

  Future<void> setWaypoint(
    Pilot pilot,
    int system, {
    required bool replace,
  }) async {
    void checkPilot() {
      if (_disposed ||
          active?.id != pilot.id ||
          !canRead(pilot, PilotAccess.waypoint)) {
        throw const SignInFailure(
          'Pilot unavailable or missing waypoint permission.',
        );
      }
    }

    checkPilot();
    final session = await _validSession(pilot);
    checkPilot();
    await esi.setWaypoint(session, system, replace: replace);
  }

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
    if (cached.access.isEmpty) return cached;
    if (!cached.expiry.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      await _run(() async {
        final entry = _entries.firstWhere((e) => e.pilot.id == pilot.id);
        await _savedSession(entry);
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
    Set<PilotAccess> pilotAccess = const {},
    CorpReport? report,
  }) => _run(() async {
    if (!ready || !configured) return;
    final previous = _sessions[expected?.id];
    // Adding a character requests everything in one consent screen. Reconnecting
    // a saved pilot keeps their grants plus any newly requested feature.
    final adding = expected == null;
    final session = await sso.login(
      homeDetails: adding || homeDetails || previous?.homeAccess == true,
      wallet: wallet || previous?.walletAccess == true,
      assets: adding || assets || previous?.assetsAccess == true,
      structures: adding || structures || previous?.structuresAccess == true,
      pilotAccess: adding
          ? PilotAccess.values.toSet()
          : {...?previous?.pilotAccess, ...pilotAccess},
      reports: adding
          ? CorpReport.values.toSet()
          : {...?previous?.reports, ?report},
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
    await _accept(session);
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
    await BridgeStore(id).clear();
    await _save(_entries.where((e) => e.pilot.id != id).toList());
    await esi.cache?.discard(id);
    _knownSystems.remove(id);
    if (wasActive && active != null) await _fetch();
  });

  Future<void> reload() => withCacheMode(CacheMode.refresh, () => _run(_fetch));
  Future<void> refreshHome() =>
      withCacheMode(CacheMode.refresh, () => _run(_fetchAll));

  // Serialize token rotations with sign-in, selection and removal. The worker
  // publishes this batch itself, so skip the normal queue listener during it.
  bool syncingQueues = false;
  bool _cancelSync = false;
  void cancelQueueSync() => _cancelSync = true;

  Future<Map<Pilot, List<Training>>?> refreshQueues({
    bool headless = false,
    Map<Pilot, PlanetaryReport?>? planetUpdates,
    Map<Pilot, MailPage?>? mailUpdates,
    Map<Pilot, List<CalendarEvent>?>? calendarUpdates,
  }) async {
    if (!ready || busy || _disposed) return null;
    final results = <Pilot, List<Training>>{};
    syncingQueues = true;
    _cancelSync = false;
    final previousError = error;
    try {
      await _run(() async {
        error = previousError;
        for (final entry in _entries.toList()) {
          if (_disposed || _cancelSync) break;
          final id = entry.pilot.id;
          try {
            final session = await _savedSession(entry);
            if (_cancelSync || _disposed) break;
            final readPlanets = session.pilotAccess.contains(
              PilotAccess.planets,
            );
            final readMail = session.pilotAccess.contains(PilotAccess.mail);
            final readCalendar = session.pilotAccess.contains(
              PilotAccess.calendar,
            );
            final (rows, fresh, report, mail, events) = await (
              session.queueAccess
                  ? _loadQueue(session)
                  : Future<List<Training>?>.value(),
              headless || !session.queueAccess
                  ? Future<SkillSheet?>.value()
                  : _optional(() => esi.skills(session)),
              planetUpdates != null && readPlanets
                  ? _optional(() => esi.planetary(session))
                  : Future<PlanetaryReport?>.value(),
              mailUpdates != null && readMail
                  ? _optional(() => esi.mailHeaders(session))
                  : Future<MailPage?>.value(),
              calendarUpdates != null && readCalendar
                  ? _optional(() => esi.calendar(session))
                  : Future<List<CalendarEvent>?>.value(),
            ).wait;
            if (_cancelSync || _disposed) break;
            if (readCalendar) calendarUpdates?[entry.pilot] = events;
            if (!headless && events != null) calendars[id] = events;
            if (readMail) mailUpdates?[entry.pilot] = mail;
            if (!headless && mail != null) {
              mailRevision[id] = (mailRevision[id] ?? 0) + 1;
            }
            if (readPlanets) planetUpdates?[entry.pilot] = report;
            if (!headless && report != null) planetReports[id] = report;
            if (rows == null) continue;
            results[(id: id, name: session.name)] = rows;
            if (headless) continue;
            // Only timestamp a skill sheet when we actually replace it.
            if (fresh != null) lastUpdated[id] = _sheetTime(id);
            final queue = Future<List<Training>?>.value(rows);
            final old = summaries[id];
            summaries[id] = (
              attributes: _optional(() => esi.attributes(session)),
              queue: queue,
              sheet: fresh == null && old != null
                  ? old.sheet
                  : Future.value(fresh),
              details: old?.details,
            );
            if (id == active?.id) {
              training = queue;
              sheet = fresh ?? sheet;
            }
          } catch (_) {
            // Preserve the last schedule and continue with the next pilot.
          }
        }
      });
      return _cancelSync ? null : results;
    } finally {
      syncingQueues = false;
    }
  }

  Future<Session> _savedSession(({Pilot pilot, String token}) entry) async {
    final id = entry.pilot.id;
    final cached = _sessions[id];
    if (cached != null &&
        cached.expiry.isAfter(DateTime.now().add(const Duration(minutes: 1)))) {
      return cached;
    }
    try {
      final session = await sso.refresh(id, entry.token);
      await _renewSaved(session);
      return session;
    } on EveUnavailable {
      if (cacheMode == CacheMode.sync) rethrow;
      final local = await _local(entry.pilot);
      if (local == null) rethrow;
      esi.cache!.disconnected(id, true);
      return _sessions[id] = local;
    } on SignInFailure {
      _forget(id);
      await esi.cache?.discard(id);
      rethrow;
    }
  }

  Future<void> _fetchAll() async {
    if (active == null || _disposed) return;
    for (final pilot in pilots) {
      corporations[pilot.id] = esi.corporation(pilot.id);
    }
    // Show saved names and any local preview before waiting for sign-in.
    notifyListeners();
    Future<void>? activeSkills;
    // Save rotated tokens serially, but let each pilot's ESI reads run
    // while the next pilot signs in. Only the active sheet gates readiness.
    for (final entry in _entries.toList()) {
      if (_disposed) break;
      final id = entry.pilot.id;
      try {
        final session = await _savedSession(entry);
        if (_disposed) break;
        if (id == active?.id) {
          activeSkills = _loadActive(session);
        } else {
          _summarize(session);
        }
      } on SignInFailure catch (failure) {
        if (id == active?.id) {
          error = failure.message;
        } else {
          summaries.remove(id);
          _sessions.remove(id);
        }
      }
      if (!_disposed) notifyListeners();
    }
    await activeSkills;
  }

  PilotSummary _summarize(Session session) {
    if (session.pilotAccess.contains(PilotAccess.fatigue) &&
        active?.id == session.id) {
      jumpFatigue[session.id] = _optional(() => esi.fatigue(session));
    } else {
      jumpFatigue.remove(session.id);
    }
    corporations.putIfAbsent(session.id, () => esi.corporation(session.id));
    return summaries[session.id] = (
      attributes: session.queueAccess
          ? _optional(() => esi.attributes(session))
          : null,
      sheet: _loadSheet(session),
      queue: session.queueAccess ? _loadQueue(session) : null,
      details: session.walletAccess ? esi.homeDetails(session) : null,
    );
  }

  Future<SkillSheet?> _loadSheet(Session session) async {
    try {
      final sheet = await esi.skills(session);
      if (_sessions[session.id] == session) {
        lastUpdated[session.id] = _sheetTime(session.id);
      }
      return sheet;
    } catch (_) {
      return null;
    }
  }

  DateTime _sheetTime(int id) =>
      esi.cache?.saved[(pilot: id, key: 'skills')] ?? DateTime.now();

  Future<void> _fetch() async {
    await _loadActive(await _savedSession(_entries.first));
  }

  Future<void> _loadActive(Session session) async {
    final summary = _summarize(session);
    training = summary.queue;
    final result = await summary.sheet;
    if (_disposed ||
        active?.id != session.id ||
        _sessions[session.id] != session) {
      return;
    }
    sheet = result;
    if (sheet == null) {
      if (session.access.isNotEmpty && esi.cache == null) {
        _sessions.remove(session.id);
      }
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
