import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:http/http.dart';

class FakeSso extends EveSso {
  FakeSso() : super(Client(), clientId: 'test');
  int next = 1;
  final queuePilots = <int>{};
  Session issue(int id) => (
    id: id,
    name: 'Pilot $id',
    access: 'temporary',
    refresh: 'token$id',
    expiry: DateTime.now().add(const Duration(minutes: 10)),
    queueAccess: queuePilots.contains(id),
  );
  @override
  Future<Session> login() async {
    queuePilots.add(next);
    return issue(next);
  }

  @override
  Future<Session> refresh(int id, String token) async {
    if (token != 'token$id') throw StateError('Wrong token');
    return issue(id);
  }
}

class FakeEsi extends Esi {
  FakeEsi() : super(Client());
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
    (id: session.id, level: 3, position: 0, start: null, finish: null),
  ];
}

class _QueueFailure extends FakeEsi {
  @override
  Future<List<Training>> queue(Session session) async =>
      throw StateError('offline');
}

void main() {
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
