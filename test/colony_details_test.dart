import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/planetary.dart';
import 'package:eve_capsuleer/planetary_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class _ColonyApi extends FakeEsi {
  final calls = <Request>[];
  bool missing = false, empty = false, failLayout = false;
  late final api = Esi(
    MockClient((request) async {
      calls.add(request);
      Response ok(Object value) => Response(jsonEncode(value), 200);
      final path = request.url.path;
      if (path == '/characters/1/planets') {
        return ok([
          {
            'planet_id': 11,
            'solar_system_id': 30,
            'planet_type': 'gas',
            'upgrade_level': 5,
            'last_update': '2026-05-01T12:00:00Z',
            'num_pins': 4,
          },
        ]);
      }
      if (path == '/characters/1/planets/11') {
        if (failLayout) return Response('', 503);
        return ok({
          'pins': [
            {
              'pin_id': 11,
              'type_id': 2543,
              'contents': [
                if (!empty) ...[
                  {'type_id': 2267, 'amount': 1001},
                  {'type_id': 2398, 'amount': 200},
                ],
              ],
            },
            {'pin_id': 12, 'type_id': 2543, 'contents': []},
            {'pin_id': 13, 'type_id': 2524, 'contents': []},
            {
              'pin_id': 14,
              'type_id': 2470,
              'factory_details': {'schematic_id': 66},
              'contents': [
                {'type_id': 2267, 'amount': 12},
              ],
            },
          ],
          'links': [{}, {}],
          'routes': [
            {
              'source_pin_id': 11,
              'destination_pin_id': 14,
              'quantity': 40.0,
              'content_type_id': 2267,
            },
          ],
        });
      }
      if (path == '/universe/names') {
        return ok([
          {'id': 30, 'name': 'Jita'},
        ]);
      }
      if (path.contains('mapPlanets')) return ok({'celestialIndex': 4});
      if (path.contains('planetSchematics')) {
        return ok({
          'name': {'en': 'Reactive Metals'},
          'cycleTime': 1800,
          'types': [
            {'typeID': 2267, 'isInput': true, 'quantity': 3000},
            {'typeID': 2398, 'isInput': false, 'quantity': 20},
          ],
        });
      }
      if (missing && path.endsWith('/2267.json')) return Response('', 503);
      final (label, capacity, volume) = switch (path.split('/').last) {
        '2543.json' => ('Gas Launchpad', 10000, null),
        '2524.json' => ('Gas Command Center', 500, null),
        '2470.json' => ('Gas Basic Industry Facility', null, null),
        '2267.json' => ('Base Metals', null, 0.005),
        '2398.json' => ('Reactive Metals', null, 0.19),
        _ => throw StateError('Unexpected lookup'),
      };
      return ok({
        'name': {'en': label},
        'capacity': capacity,
        'volume': volume,
      });
    }),
  );

  @override
  Future<PlanetaryReport> planetary(Session session) => api.planetary(session);
  @override
  Future<ColonyCatalog> colonyCatalog(ColonyLayout layout) =>
      api.colonyCatalog(layout);
}

FakeSso _sso() => FakeSso.saved([1, 2])..pilotGrants[1] = {PilotAccess.planets};

void main() {
  test('colony reference lookups are public, on demand, cached and recover from missing volumes', () async {
    final api = _ColonyApi()..missing = true;
    final layout = (await api.planetary(_sso().issue(1)))
        .colonies
        .single
        .layout!;
    expect(api.calls.where((c) => c.url.path.contains('/types/')), isEmpty);
    final first = await api.colonyCatalog(layout);
    expect(first.incomplete, isTrue);
    expect(first.totalStorage(layout), (capacity: 20500, used: null));
    expect(first.used(layout.pins[1]), 0);
    expect(
      first.used(PlanetPin.fromJson({'pin_id': 100, 'type_id': 2543})),
      isNull,
    );
    final before = api.calls.length;
    api.missing = false;
    final second = await api.colonyCatalog(layout);
    expect(api.calls.length, before + 1);
    expect(second.totalStorage(layout)!.used, closeTo(43.005, 0.00001));
    expect(second.storage(layout), hasLength(3));
    expect(second.pinName(layout, layout.pins[1]), 'Gas Launchpad 2');
    expect(layout.routes.single.item.type, 2267);
    expect(second.schematics[66]!.seconds, 1800);
    for (final request in api.calls.where(
      (c) => c.url.host == 'sde.evetech.net',
    )) {
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.body, isEmpty);
    }
  });

  testWidgets(
    'open a planet, inspect storage, refresh inventory and expand factory routes',
    (tester) async {
      const channel = MethodChannel('eve_capsuleer/queue');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'minutes': 0},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final api = _ColonyApi();
      final roster = CharacterRoster(_sso(), api);
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlanetaryScreen(roster, roster.active!)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jita IV'));
      await tester.pumpAndSettle();
      void checkLocation() {
        expect(find.text('Planet'), findsOneWidget);
        expect(find.text('Jita IV'), findsOneWidget);
        expect(find.text('Solar system'), findsOneWidget);
        expect(find.text('Jita'), findsOneWidget);
      }

      checkLocation();
      expect(find.text('Gas Launchpad 1'), findsOneWidget);
      expect(find.text('Pin #11'), findsOneWidget);
      expect(find.text('Gas Launchpad 2'), findsOneWidget);
      expect(find.text('Pin #12'), findsOneWidget);
      expect(find.text('43.005 m³ of 20,500 m³ used'), findsOneWidget);
      expect(find.text('9,956.995 m³ free'), findsOneWidget);
      expect(find.text('Base Metals'), findsOneWidget);
      expect(find.text('1,001 units'), findsOneWidget);
      expect(
        api.calls.where((c) => c.url.path.endsWith('/planets/11')),
        hasLength(1),
      );
      api.empty = true;
      await tester.tap(find.byTooltip('Refresh planet'));
      await tester.pumpAndSettle();
      expect(find.text('0 m³ of 20,500 m³ used'), findsOneWidget);
      await tester.tap(find.text('Installations'));
      await tester.pumpAndSettle();
      checkLocation();
      expect(find.text('Pin #11'), findsOneWidget);
      expect(find.text('Pin #12'), findsOneWidget);
      expect(find.text('Pin #14'), findsOneWidget);
      expect(find.textContaining('4 installations'), findsOneWidget);
      await tester.tap(find.text('Gas Basic Industry Facility'));
      await tester.pumpAndSettle();
      expect(find.text('Needs 3,000 × Base Metals'), findsOneWidget);
      expect(find.text('Produces 20 × Reactive Metals'), findsOneWidget);
      expect(find.text('40 × Base Metals ← Gas Launchpad 1'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -220));
      await tester.pumpAndSettle();
      checkLocation();
      api.failLayout = true;
      await tester.tap(find.byTooltip('Refresh planet'));
      await tester.pumpAndSettle();
      expect(find.text('Colony layout unavailable.'), findsOneWidget);
      checkLocation();
      api.failLayout = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Gas Basic Industry Facility'), findsOneWidget);
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(find.text('Pilot unavailable.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
