import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/local_date.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:eve_capsuleer/server_panel.dart';
import 'package:eve_capsuleer/server_status.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class PublicEsi extends FakeEsi {
  PublicEsi(this.status);
  final ServerStatus status;
  @override
  ServerStatus get server => status;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final requests = <Request>[];
  late ServerStatus server;
  late DateTime now;
  int players = 0, code = 200;
  bool vip = false, failed = false;
  String health = 'operational';
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    requests.clear();
    players = 32109;
    code = 200;
    vip = false;
    failed = false;
    health = 'operational';
    now = DateTime.utc(2026, 12, 19, 19, 15);
    server = ServerStatus(
      MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'esi.evetech.net') {
          return Response(
            jsonEncode({
              'players': players,
              'server_version': '123456',
              'start_time': '2026-12-19T11:05:00Z',
              'vip': vip,
            }),
            code,
            headers: {
              'Cache-Control': 'max-age=30',
              if (code == 429) 'Retry-After': '120',
            },
          );
        }
        if (failed) throw ClientException('Network unavailable');
        return Response(
          jsonEncode({
            'components': [
              {
                'id': 'other',
                'name': 'Game Server',
                'group_id': 'another',
                'status': 'major_outage',
              },
              {
                'id': 'tq',
                'group': true,
                'name': 'Tranquility',
                'status': 'partial_outage',
              },
              {'group_id': 'tq', 'name': 'Game Server', 'status': health},
              {
                'group_id': 'tq',
                'name': 'Login',
                'status': 'degraded_performance',
              },
              {'name': 'EVE Swagger Interface (ESI)', 'status': 'operational'},
            ],
          }),
          200,
          headers: {'Cache-Control': 'max-age=10'},
        );
      }),
      userAgent: 'Test Capsuleer',
      compatibilityDate: '2026-12-17',
      clock: () => now,
    );
  });

  test('public status uses no pilot data, shares requests and respects each cache lifetime', () async {
    expect(server.state, ServiceState.checking);
    await Future.wait([server.refresh(), server.refresh()]);
    expect(
      requests.map((r) => r.url.toString()),
      unorderedEquals([
        'https://esi.evetech.net/status',
        'https://status.eveonline.com/api/v2/components.json',
      ]),
    );
    for (final r in requests) {
      expect(r.headers.containsKey('Authorization'), isFalse);
      expect(r.method, 'GET');
      expect(r.headers['User-Agent'], 'Test Capsuleer');
    }
    expect(server.state, ServiceState.online);
    expect(server.population!.players, 32109);
    expect(server.services!.login, ServiceState.degraded);
    expect(server.services!.esi, ServiceState.online);
    now = now.add(const Duration(seconds: 11));
    await server.refresh();
    expect(requests, hasLength(3));
    expect(requests.last.url.host, 'status.eveonline.com');
    expect(server.countedAt, now.subtract(const Duration(seconds: 11)));
  });

  test('VIP, maintenance and outages are distinct from missing reports and zero players', () async {
    players = 0;
    vip = true;
    failed = true;
    await server.refresh();
    expect(server.state, ServiceState.restricted);
    expect(server.population!.players, 0);
    now = now.add(const Duration(minutes: 1));
    failed = false;
    health = 'under_maintenance';
    await server.refresh();
    expect(server.state, ServiceState.maintenance);
    health = 'major_outage';
    code = 503;
    now = now.add(const Duration(minutes: 1));
    await server.refresh();
    expect(server.state, ServiceState.outage);
    expect(server.population, isNull);
    failed = true;
    now = now.add(const Duration(minutes: 1));
    await server.refresh();
    expect(server.state, ServiceState.unknown);
    expect(server.lastCount!.players, 0);
  });

  test('invalid counts and throttling preserve the last valid snapshot until recovery', () async {
    await server.refresh();
    now = now.add(const Duration(minutes: 2));
    expect(server.population, isNull);
    players = -1;
    await server.refresh();
    expect(server.population, isNull);
    expect(server.lastCount!.players, 32109);
    code = 429;
    await server.refresh();
    players = 40000;
    code = 200;
    now = now.add(const Duration(minutes: 1));
    await server.refresh();
    expect(server.population, isNull);
    now = now.add(const Duration(minutes: 1));
    await server.refresh();
    expect(server.population!.players, 40000);
  });

  testWidgets(
    'Home opens public details with formatted population, UTC and explicit stale state',
    (t) async {
      final roster = CharacterRoster(FakeSso(), PublicEsi(server));
      addTearDown(roster.dispose);
      await t.pumpWidget(
        TimeScope(
          mode: TimeMode.eve,
          change: (_) {},
          child: MaterialApp(home: MainScreen(characters: roster)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('32,109 players'), findsOneWidget);
      await t.tap(find.text('Tranquility'));
      await t.pumpAndSettle();
      expect(find.text('Server status'), findsOneWidget);
      expect(find.text('123456'), findsOneWidget);
      expect(find.text('08:10:00'), findsOneWidget);
      expect(find.text('2026-12-19  11:05 UTC'), findsOneWidget);
      expect(find.text('Degraded'), findsOneWidget);
      expect(requests, hasLength(2));
      code = 503;
      failed = true;
      now = now.add(const Duration(minutes: 1));
      await t.tap(find.byTooltip('Refresh server status'));
      await t.pumpAndSettle();
      expect(find.text('Last known player count'), findsOneWidget);
      expect(find.text('Uptime at last check'), findsOneWidget);
      expect(find.text('Players online'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('32,109 players'), findsNothing);
    },
  );

  testWidgets(
    'signed-out pilots can refresh Home and open status from More on a phone',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final roster = CharacterRoster(FakeSso(), PublicEsi(server));
      addTearDown(roster.dispose);
      await t.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
      await t.pumpAndSettle();
      now = now.add(const Duration(seconds: 31));
      players = 45678;
      await t.tap(find.byTooltip('Refresh pilots'));
      await t.pumpAndSettle();
      expect(find.text('45,678 players'), findsOneWidget);
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Server status'), 120);
      await t.pumpAndSettle();
      await t.tap(find.text('Server status'));
      await t.pumpAndSettle();
      expect(find.text('Players online'), findsOneWidget);
      expect(find.text('45,678'), findsOneWidget);
      expect(requests, hasLength(4));
    },
  );

  testWidgets('automatic checks pause behind routes and while backgrounded', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(home: Scaffold(body: ServerPanel(server, compact: true))),
    );
    await t.pumpAndSettle();
    expect(requests, hasLength(2));
    now = now.add(const Duration(minutes: 1));
    await t.pump(const Duration(minutes: 1));
    expect(requests, hasLength(4));
    final navigator = Navigator.of(t.element(find.text('Tranquility')));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Another screen')),
      ),
    );
    await t.pumpAndSettle();
    now = now.add(const Duration(minutes: 1));
    await t.pump(const Duration(minutes: 1));
    expect(requests, hasLength(4));
    navigator.pop();
    await t.pumpAndSettle();
    expect(requests, hasLength(6));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 1));
    await t.pump(const Duration(minutes: 1));
    expect(requests, hasLength(6));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(requests, hasLength(8));
  });
}
