import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

class FakeSso extends EveSso {
  FakeSso() : super(Client(), clientId: 'test');
  // Restore pilots from before new sign-ins requested all feature scopes.
  factory FakeSso.saved([List<int> ids = const [1]]) {
    FlutterSecureStorage.setMockInitialValues({
      'eve.characters.v1.test': jsonEncode([
        for (final id in ids)
          {'id': id, 'name': 'Pilot $id', 'refresh': 'token$id'},
      ]),
    });
    return FakeSso()
      ..queuePilots.addAll(ids)
      ..next = ids.first;
  }

  int next = 1;
  final homePilots = <int>{};
  final queuePilots = <int>{};
  final wallets = <int>{};
  final assetPilots = <int>{};
  final structurePilots = <int>{};
  final pilotGrants = <int, Set<PilotAccess>>{};
  final access = <int, Set<CorpReport>>{};
  Session issue(int id) => (
    id: id,
    name: 'Pilot $id',
    access: 'temporary',
    refresh: 'token$id',
    expiry: DateTime.now().add(const Duration(minutes: 10)),
    queueAccess: queuePilots.contains(id),
    homeAccess: homePilots.contains(id),
    walletAccess: wallets.contains(id),
    assetsAccess: assetPilots.contains(id),
    structuresAccess: structurePilots.contains(id),
    pilotAccess: pilotGrants[id] ?? const {},
    reports: access[id] ?? const {},
  );
  @override
  Future<Session> login({
    bool homeDetails = false,
    bool wallet = false,
    bool assets = false,
    bool structures = false,
    Set<PilotAccess> pilotAccess = const {},
    Set<CorpReport> reports = const {},
  }) async {
    queuePilots.add(next);
    if (homeDetails) homePilots.add(next);
    if (wallet || homeDetails) wallets.add(next);
    if (assets) assetPilots.add(next);
    if (structures) structurePilots.add(next);
    pilotGrants[next] = pilotAccess;
    access[next] = reports;
    return issue(next);
  }

  @override
  Future<Session> refresh(int id, String token) async {
    if (token != 'token$id') throw StateError('Wrong token');
    return issue(id);
  }
}

class FakeEsi extends Esi {
  FakeEsi() : super(MockClient((_) async => Response('', 503)));
  @override
  Future<JumpFatigue> fatigue(Session session) async =>
      (expiry: null, lastJump: null, updated: null);
  @override
  Future<List<ReportRow>> corporationReport(
    Session session,
    int id,
    CorpReport report,
  ) async => [
    (label: 'Private data for ${session.name}', value: null, balance: null),
  ];
  @override
  Future<Corporation?> corporation(int pilot) async => (
    id: 77,
    name: 'Example Corp',
    ticker: 'EX',
    members: 30,
    ceo: 'CEO Example',
    alliance: null,
    founded: '2020-01-01',
    iskTax: 5,
    lpTax: 0,
    npc: false,
  );
  @override
  Future<SkillSheet> skills(Session session) async => (
    total: session.id * 100,
    unallocated: 20,
    skills: [(id: session.id, trained: 2, active: 1, points: 100)],
  );
  @override
  Future<Map<int, String>> skillNames(Iterable<int> skills) async => {
    for (final id in skills) id: 'Test skill $id',
  };
  @override
  Future<List<Training>> queue(Session session) async => [
    (
      id: session.id,
      level: 3,
      position: 0,
      startSp: null,
      endSp: null,
      start: null,
      finish: null,
    ),
  ];
}

class _SlowLogin extends FakeSso {
  final started = Completer<void>();
  final resume = Completer<void>();
  final refreshed = <int>[];

  @override
  Future<Session> refresh(int id, String token) async {
    refreshed.add(id);
    if (id == 1) {
      started.complete();
      await resume.future;
    }
    return super.refresh(id, token);
  }
}

class _SlowSkills extends FakeEsi {
  final resume = Completer<void>();
  @override
  Future<SkillSheet> skills(Session session) async {
    if (session.id == 1) await resume.future;
    return super.skills(session);
  }
}

class _QueueFailure extends FakeEsi {
  @override
  Future<List<Training>> queue(Session session) async =>
      throw StateError('offline');
}

void main() {
  test('Home publishes saved pilots before sign-in and overlaps skill reads with the next login', () async {
    FakeSso.saved([1, 2]);
    final sso = _SlowLogin()..queuePilots.addAll([1, 2]);
    final esi = _SlowSkills();
    final roster = CharacterRoster(sso, esi);
    addTearDown(roster.dispose);
    final visible = <int>{};
    final summaries = <int>{};
    roster.addListener(() {
      if (!roster.ready || !roster.busy) return;
      visible.addAll(roster.pilots.map((p) => p.id));
      summaries.addAll(roster.summaries.keys);
    });
    final loading = roster.load();
    await sso.started.future;
    final beforeLogin = visible.toList();
    final firstRefresh = sso.refreshed.toList();
    sso.resume.complete();
    await Future<void>.delayed(Duration.zero);
    final beforeSkills = summaries.toList();
    esi.resume.complete();
    await loading;
    expect(beforeLogin, [1, 2]);
    expect(firstRefresh, [1]);
    expect(beforeSkills, [1, 2]);
    expect(sso.refreshed, [1, 2]);
    expect(roster.points, 100);
    expect(roster.active?.id, 1);
    expect((await roster.summaries[2]!.sheet)?.total, 200);
  });
  test(
    'report access stays with the authorized pilot and corporation',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final sso = FakeSso.saved([1, 2]);
      final roster = CharacterRoster(sso, FakeEsi());
      await roster.load();
      final one = roster.active!;
      sso.next = 2;
      await roster.select(2);
      await roster.authorizeReport(one, CorpReport.members);
      expect(roster.error, contains('Select Pilot 1'));
      expect(roster.authorizedFor(one, CorpReport.members), isFalse);
      sso.next = 1;
      await roster.authorizeReport(one, CorpReport.members);
      await roster.authorizeReport(one, CorpReport.divisions);
      expect(roster.active?.id, 2);
      expect(roster.authorizedFor(one, CorpReport.members), isTrue);
      expect(roster.authorizedFor(roster.active!, CorpReport.members), isFalse);
      await expectLater(
        roster.readReport(one, 78, CorpReport.members),
        throwsA(isA<SignInFailure>()),
      );
      expect(
        (await roster.readReport(one, 77, CorpReport.members)).single.label,
        'Private data for Pilot 1',
      );
    },
  );
  test(
    'switching pilots clears the previous queue and restores access',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final sso = FakeSso();
      final roster = CharacterRoster(sso, FakeEsi());
      await roster.load();
      await roster.add();
      expect((await roster.training)!.single.id, 1);
      sso.next = 2;
      await roster.add();
      expect((await roster.training)!.single.id, 2);
      await roster.select(1);
      expect((await roster.training)!.single.id, 1);
      await roster.remove(1);
      expect((await roster.training)!.single.id, 2);
      await roster.remove(2);
      expect(roster.training, isNull);
    },
  );
  test('queue failure leaves skills available', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(FakeSso(), _QueueFailure());
    await roster.load();
    await roster.add();
    expect(roster.training, isNotNull);
    expect(await roster.training, isNull);
    expect(roster.points, 100);
    expect(roster.error, isNull);
  });
  test('display a safe sign-in diagnosis and keep the roster unchanged', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final client = Client();
    addTearDown(client.close);
    final roster = CharacterRoster(
      EveSso(
        client,
        openBrowser: (url) async =>
            '$callback?error=access_denied&state=${url.queryParameters['state']}',
      ),
      FakeEsi(),
    );
    await roster.load();
    await roster.add();
    expect(roster.error, contains('did not grant access'));
    expect(roster.active, isNull);
    expect(roster.busy, isFalse);
  });
  test('add, deduplicate, switch, restore and forget characters', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso();
    final c = CharacterRoster(sso, FakeEsi());
    await c.load();
    await c.add();
    await c.add();
    expect(c.pilots.length, 1);
    sso.next = 2;
    await c.add();
    expect(c.points, 200);
    await c.select(1);
    expect(c.points, 100);
    final data = await const FlutterSecureStorage().readAll();
    expect(data.values.single, isNot(contains('temporary')));
    final restored = CharacterRoster(sso, FakeEsi());
    await restored.load();
    expect(restored.active?.id, 1);
    expect(restored.points, 100);
    await restored.remove(1);
    expect(restored.points, 200);
    await restored.remove(2);
    expect(restored.active, isNull);
    expect(restored.points, isNull);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });
}
