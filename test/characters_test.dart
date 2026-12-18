import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:http/http.dart';

class FakeSso extends EveSso {
  FakeSso() : super(Client(), clientId: 'test');
  int next = 1;
  Session issue(int id) => (
    id: id,
    name: 'Pilot $id',
    access: 'temporary',
    refresh: 'token$id',
    expiry: DateTime.now().add(const Duration(minutes: 10)),
  );
  @override
  Future<Session> login() async => issue(next);
  @override
  Future<Session> refresh(int id, String token) async {
    if (token != 'token$id') throw StateError('Wrong token');
    return issue(id);
  }
}

class FakeEsi extends Esi {
  FakeEsi() : super(Client());
  @override
  Future<int> skillPoints(Session session) async => session.id * 100;
}

void main() {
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
