import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/jump_bridges.dart';
import 'package:eve_capsuleer/route_map.dart';
import 'package:eve_capsuleer/routes.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

const jita = 30000142, amarr = 30002187, perimeter = 30000144;

class RouteEsi extends FakeEsi {
  final writes = <Request>[];
  int status = 204;
  late final api = Esi(
    MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/characters/1/location') {
        return Response('{"solar_system_id":30000142}', 200);
      }
      writes.add(request);
      return Response('', status);
    }),
  );
  @override
  Future<int> currentSystem(Session session) => api.currentSystem(session);
  @override
  Future<void> setWaypoint(
    Session session,
    int system, {
    required bool replace,
  }) => api.setWaypoint(session, system, replace: replace);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RouteMap map;
  late RouteEsi esi;
  late CharacterRoster roster;
  late FakeSso sso;
  setUpAll(() async => map = await RouteMap.load());
  setUp(() async {
    esi = RouteEsi();
    sso = FakeSso.saved([1, 2])
      ..homePilots.add(1)
      ..pilotGrants[1] = {PilotAccess.calendar};
    roster = CharacterRoster(sso, esi);
    await roster.load();
  });
  tearDown(() => roster.dispose());

  test(
    'directed bridges affect every mode without changing the shared gate map',
    () {
      final link = JumpBridge(jita, amarr, both: false);
      final one = BridgeNetwork([link]);
      final both = one.add([const JumpBridge(amarr, jita, both: false)]);
      for (final mode in RouteMode.values) {
        expect(map.route(jita, amarr, mode, bridges: one.edges), hasLength(2));
        expect(
          map.route(amarr, jita, mode, bridges: one.edges)!.length,
          greaterThan(2),
        );
        expect(map.route(amarr, jita, mode, bridges: both.edges), hasLength(2));
        expect(map.route(jita, amarr, mode)!.length, greaterThan(2));
      }
      expect(BridgeNetwork([link.toggle()]).edges, isEmpty);
      expect(BridgeNetwork([link], enabled: false).edges, isEmpty);
      expect(both.links, hasLength(1));
    },
  );

  test('list import pairs directed IDs, accepts system IDs and reports invalid lines', () {
    final parsed = parseBridges(
      '# sample\n1020000000011 Jita → Amarr\n1020000000022 amarr -> JITA\n'
      '0 Jita → Amarr\n30000144 <-> Amarr\nJita -> Jita\nunknown -> Amarr\n'
      'Jita, Perimeter',
      map,
    );
    expect(parsed.invalid, [6, 7]);
    final net = BridgeNetwork(parsed.links);
    expect(net.links, hasLength(3));
    expect(net.edges[jita]![amarr], 1020000000011);
    expect(net.edges[amarr]![jita], 1020000000022);
    expect(net.edges[amarr], contains(perimeter));
    expect(net.edges[perimeter], contains(jita));
  });

  test(
    'secure bridge settings persist independently and clear on pilot removal',
    () async {
      const store = BridgeStore(1);
      final network = BridgeNetwork([
        const JumpBridge(jita, amarr, entry: 1234567890123),
      ], enabled: false);
      await store.save(network);
      final loaded = await store.load(map);
      expect(loaded.enabled, isFalse);
      expect(loaded.links.single.entry, 1234567890123);
      expect((await const BridgeStore(2).load(map)).links, isEmpty);
      await roster.remove(1);
      expect((await store.load(map)).links, isEmpty);
    },
  );

  test(
    'Jita to Amarr matches the three ESI reference jump counts for this build',
    () {
      expect(map.search(' JITA ').first.id, jita);
      expect(map.search('30002187').first.name, 'Amarr');
      for (final mode in RouteMode.values) {
        final path = map.route(jita, amarr, mode)!;
        expect(path.first.id, jita);
        expect(path.last.id, amarr);
        for (int i = 1; i < path.length; i++) {
          expect(path[i - 1].gates, contains(path[i].id));
        }
        if (map.build == 3857798) {
          expect(path.length - 1, [11, 34, 40][mode.index], reason: mode.label);
        }
        if (mode == RouteMode.safer) {
          expect(path.every((s) => s.band == SecurityBand.high), isTrue);
        }
      }
    },
  );
  test('security boundaries, zero jumps and disconnected systems', () {
    StarSystem at(double sec) => StarSystem(1, 'A', 'B', sec, []);
    expect(at(0.45).band, SecurityBand.high);
    expect(at(0.449).rating, '0.4');
    expect(at(0.01).rating, '0.1');
    expect(at(0).band, SecurityBand.nullSec);
    expect(at(-0.03).rating, '0.0');
    expect(map.route(jita, jita, RouteMode.shortest), hasLength(1));
    final isolated = map.systems.values.firstWhere((s) => s.gates.isEmpty);
    expect(map.route(isolated.id, jita, RouteMode.safer), isNull);
    expect(map.route(jita, -9, RouteMode.shortest), isNull);
  });
  test('only the active authorized pilot can send, failed commands are never retried', () async {
    final pilot = roster.active!;
    expect(await roster.currentSystem(pilot), jita);
    await expectLater(
      roster.setWaypoint(pilot, amarr, replace: true),
      throwsA(isA<SignInFailure>()),
    );
    expect(esi.writes, isEmpty);
    await roster.connectWaypoints(pilot);
    expect(roster.canRead(pilot, PilotAccess.calendar), isTrue);
    esi.status = 403;
    await expectLater(
      roster.setWaypoint(pilot, amarr, replace: false),
      throwsA(isA<SignInFailure>()),
    );
    esi.status = 503;
    await expectLater(
      roster.setWaypoint(pilot, amarr, replace: true),
      throwsStateError,
    );
    await roster.select(2);
    await expectLater(
      roster.setWaypoint(pilot, amarr, replace: true),
      throwsA(isA<SignInFailure>()),
    );
    expect(esi.writes, hasLength(2));
  });

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label).first);
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String field, String system) async {
    await tap(t, field);
    await t.enterText(find.byType(TextField), system);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, system).last);
    await t.pumpAndSettle();
  }

  testWidgets('add a bridge, switch to gates, then delete it', (t) async {
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(home: RoutesScreen(roster, map: map)));
    await t.pumpAndSettle();
    await choose(t, 'Destination', 'Amarr');
    await tap(t, 'Jump bridges');
    await tap(t, 'Add bridge');
    await choose(t, 'Entry system', 'Jita');
    await choose(t, 'Exit system', 'Amarr');
    await tap(t, 'Add to list');
    await tap(t, 'Save');
    expect(find.text('1 jump'), findsOneWidget);
    expect(find.text('Jump bridge · Jita → Amarr'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(find.text('11 jumps'), findsOneWidget);
    expect((await const BridgeStore(1).load(map)).enabled, isFalse);
    await tap(t, 'Jump bridges');
    await t.tap(find.byTooltip('Remove bridge'));
    await t.pumpAndSettle();
    await tap(t, 'Save');
    expect((await const BridgeStore(1).load(map)).links, isEmpty);
    expect(esi.writes, isEmpty);
  });

  testWidgets('import requires preview and sends only confirmed entry ID', (
    t,
  ) async {
    await roster.connectWaypoints(roster.active!);
    await t.pumpWidget(MaterialApp(home: RoutesScreen(roster, map: map)));
    await t.pumpAndSettle();
    await choose(t, 'Destination', 'Amarr');
    await tap(t, 'Jump bridges');
    await tap(t, 'Paste list');
    await t.enterText(
      find.byType(TextField),
      '1020000000011 Jita → Amarr\nbad',
    );
    await tap(t, 'Preview');
    expect(find.textContaining('Unrecognized lines'), findsOneWidget);
    expect(find.text('Merge bridges'), findsNothing);
    await t.enterText(find.byType(TextField), '1020000000011 Jita → Amarr');
    await t.pumpAndSettle();
    await tap(t, 'Preview');
    await tap(t, 'Merge bridges');
    await tap(t, 'Save');
    await t.scrollUntilVisible(
      find.text('Send entry structure to EVE'),
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await tap(t, 'Send entry structure to EVE');
    expect(esi.writes, isEmpty);
    expect(find.textContaining('#1020000000011'), findsOneWidget);
    await tap(t, 'Add waypoint');
    expect(
      esi.writes.single.url.queryParameters['destination_id'],
      '1020000000011',
    );
    expect(
      esi.writes.single.url.queryParameters['clear_other_waypoints'],
      'false',
    );
  });

  testWidgets(
    'signed out users can plan, add stops, reverse, and change preference',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final guest = CharacterRoster(FakeSso(), esi);
      addTearDown(guest.dispose);
      await guest.load();
      await t.pumpWidget(MaterialApp(home: RoutesScreen(guest, map: map)));
      await t.pumpAndSettle();
      await choose(t, 'Start system', 'Jita');
      await choose(t, 'Destination', 'Amarr');
      expect(find.text('11 jumps'), findsOneWidget);
      await tap(t, 'Safer');
      expect(find.text('34 jumps'), findsOneWidget);
      await tap(t, 'Shortest');
      await choose(t, 'Add stop', 'Perimeter');
      expect(find.byTooltip('Remove stop'), findsOneWidget);
      expect(find.text('11 jumps'), findsNothing);
      await t.tap(find.byTooltip('Reverse route'));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Amarr').first).dy,
        lessThan(t.getTopLeft(find.text('Jita').first).dy),
      );
      await t.tap(find.byTooltip('Remove stop'));
      await t.pumpAndSettle();
      expect(find.text('11 jumps'), findsOneWidget);
      expect(find.text('Send to EVE'), findsNothing);
    },
  );

  testWidgets(
    'authorization and cancel send nothing, append and replace send only the selected system',
    (t) async {
      await t.pumpWidget(MaterialApp(home: RoutesScreen(roster, map: map)));
      await t.pumpAndSettle();
      expect(find.text('Jita'), findsOneWidget);
      await choose(t, 'Destination', 'Perimeter');
      expect(find.text('1 jump'), findsOneWidget);
      await tap(t, 'Send to EVE');
      await tap(t, 'Authorize with EVE');
      expect(esi.writes, isEmpty);
      await tap(t, 'Send to EVE');
      await tap(t, 'Cancel');
      expect(esi.writes, isEmpty);
      for (final action in ['Add waypoint', 'Set destination']) {
        await tap(t, 'Send to EVE');
        await tap(t, action);
        final call = esi.writes.last;
        expect(call.method, 'POST');
        expect(call.headers['Authorization'], 'Bearer temporary');
        expect(call.url.path, '/ui/autopilot/waypoint');
        expect(call.url.queryParameters, {
          'destination_id': '$perimeter',
          'add_to_beginning': 'false',
          'clear_other_waypoints': (action == 'Set destination').toString(),
        });
      }
      expect(esi.writes, hasLength(2));
    },
  );
}
