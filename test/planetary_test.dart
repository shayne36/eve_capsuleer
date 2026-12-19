import 'dart:convert';

import 'package:eve_capsuleer/background_sync.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:eve_capsuleer/planetary.dart';
import 'package:eve_capsuleer/planetary_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class _Planets extends FakeEsi {
  int status = 200;
  bool empty = false, partial = false, offlineNames = false;
  final requests = <Request>[];
  final now = DateTime.now().toUtc();
  late final api = Esi(
    MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (request.url.host == 'sde.evetech.net') {
        if (offlineNames) return Response('', 503);
        return path.endsWith('11.json')
            ? Response('{"celestialIndex":4}', 200)
            : Response(
                '{"celestialIndex":9,"uniqueName":{"en":"Homeworld"}}',
                200,
              );
      }
      if (path == '/universe/names') {
        if (offlineNames) return Response('', 503);
        return Response(
          '[{"id":30,"name":"Jita"},{"id":33,"name":"Noble Gas"}]',
          200,
        );
      }
      if (path.endsWith('/planets')) {
        return Response(
          jsonEncode([
            if (!empty)
              for (final id in [12, 11])
                {
                  'planet_id': id,
                  'planet_type': 'gas',
                  'solar_system_id': 30,
                  'upgrade_level': 5,
                  'last_update': '2026-05-01T00:00:00Z',
                  'num_pins': 5,
                },
          ]),
          status,
        );
      }
      if (path.endsWith('/12')) {
        return Response('{"pins":[]}', partial ? 503 : 200);
      }
      return Response(
        jsonEncode({
          'pins': [
            {'pin_id': 5, 'type_id': 2470, 'factory_details': {}},
            for (final hours in [-1, 8, 2, 0])
              {
                'pin_id': 100 + hours,
                'type_id': 2848,
                'extractor_details': {
                  'heads': [{}, {}],
                  'product_type_id': 33,
                  'qty_per_cycle': 42,
                  'cycle_time': 900,
                },
                'install_time': now
                    .subtract(const Duration(hours: 2))
                    .toIso8601String(),
                if (hours != 0)
                  'expiry_time': now
                      .add(Duration(hours: hours))
                      .toIso8601String(),
              },
          ],
        }),
        200,
      );
    }),
  );

  @override
  Future<PlanetaryReport> planetary(Session session) => api.planetary(session);
}

void main() {
  test(
    'planetary grants, private layouts, public names and partial results',
    () async {
      final sso = FakeSso.saved([1, 2])..pilotGrants[1] = {PilotAccess.jobs};
      final api = _Planets()..partial = true;
      final roster = CharacterRoster(sso, api);
      addTearDown(roster.dispose);
      await roster.load();
      final pilot = roster.active!;
      await expectLater(roster.planetary(pilot), throwsA(isA<SignInFailure>()));
      expect(api.requests, isEmpty);
      await roster.connectPlanets(pilot);
      expect(sso.pilotGrants[1], {PilotAccess.jobs, PilotAccess.planets});
      final data = await roster.planetary(pilot);
      expect(data.colonies.map(data.planet), ['Jita IV', 'Homeworld']);
      expect(data.colonies.last.extractors, isNull);
      final pins = data.colonies.first.extractors!;
      expect(pins, hasLength(4));
      expect(pins[2].progress(api.now), 0.5);
      expect(pins.last.progress(api.now), isNull);
      expect(pins.first.active(api.now), isFalse);
      expect(data.resource(pins.first), 'Noble Gas');
      final schedule = jsonDecode(data.schedule) as Map;
      expect(schedule['11'], hasLength(3));
      expect(schedule['12'], isNull);
      for (final request in api.requests) {
        final private = request.url.path.startsWith('/characters/1/planets');
        expect(
          request.headers['Authorization'],
          private ? 'Bearer temporary' : null,
        );
      }
      api.partial = false;
      expect(
        jsonDecode((await roster.planetary(pilot)).schedule)['12'],
        isEmpty,
      );
      await roster.select(2);
      await expectLater(roster.planetary(pilot), throwsA(isA<SignInFailure>()));
      expect(roster.canRead(roster.active!, PilotAccess.planets), isFalse);
      await roster.remove(1);
      expect(roster.planetReports, isEmpty);
    },
  );

  test(
    'automatic sync remains independent of queue grants and ESI outages',
    () async {
      final sso = FakeSso.saved([1, 2])
        ..pilotGrants[1] = {PilotAccess.planets}
        ..queuePilots.remove(1);
      final api = _Planets()..offlineNames = true;
      final roster = CharacterRoster(sso, api);
      addTearDown(roster.dispose);
      await roster.load(queuesOnly: true);
      final batch = await queueBatch(roster, headless: true);
      final updates = batch['planets'] as List;
      expect(batch['planetTotal'], 1);
      expect(batch['planetUpdated'], 1);
      expect(updates.single['id'], '1');
      expect(updates.single['schedule'], contains('Planet #11'));
      expect(updates.single['schedule'], contains('Resource #33'));
      expect((batch['queues'] as List).single['id'], '2');
      expect(jsonEncode(batch), isNot(contains('temporary')));
      expect(jsonEncode(batch), isNot(contains('token')));
      api.status = 503;
      final failed = await queueBatch(roster, headless: true);
      expect(failed['planets'], isEmpty);
      expect(failed['planetUpdated'], 0);
      expect(failed['queues'], hasLength(1));
      api.status = 200;
      api.empty = true;
      final cleared = await queueBatch(roster, headless: true);
      expect((cleared['planets'] as List).single['schedule'], '{}');
    },
  );

  testWidgets(
    'More opens authorization, colonies, sorted timers and per-pilot alerts',
    (tester) async {
      const channel = MethodChannel('eve_capsuleer/queue');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return {'minutes': call.arguments['minutes'] ?? 0};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final api = _Planets();
      final roster = CharacterRoster(FakeSso.saved(), api);
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MoreScreen(roster))),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await tap('Planetary Industry');
      expect(find.text(PilotAccess.planets.scope), findsOneWidget);
      expect(api.requests, isEmpty);
      await tap('Authorize with EVE');
      expect(find.text('Jita IV'), findsOneWidget);
      expect(find.text('Homeworld'), findsOneWidget);
      expect(find.text('Extractors active  2 / 4'), findsOneWidget);
      expect(calls.last.method, 'planetSync');
      await tap('Off');
      await tap('1 hour');
      expect(calls.last.method, 'planetConfigure');
      expect(calls.last.arguments['minutes'], 60);
      expect(calls.last.arguments['id'], '1');
      await tap('Extractors');
      final timers = find.textContaining(' remaining');
      expect(timers, findsNWidgets(2));
      final first = tester.widget<Text>(timers.first).data!;
      expect(first, startsWith('0'));
      expect(
        first.compareTo(tester.widget<Text>(timers.last).data!),
        isNegative,
      );
      api.status = 503;
      await tester.tap(find.byTooltip('Refresh colonies'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Showing previous colonies'), findsOneWidget);
      api.status = 200;
      api.empty = true;
      await tap('Retry');
      expect(find.text('No extractors installed.'), findsOneWidget);
      await tap('Colonies');
      expect(find.text('No planetary colonies.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('active countdown ticks and transitions to expired', (
    tester,
  ) async {
    const channel = MethodChannel('eve_capsuleer/queue');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => {'minutes': 0});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final sso = FakeSso.saved()..pilotGrants[1] = {PilotAccess.planets};
    final api = _Planets();
    final roster = CharacterRoster(sso, api);
    addTearDown(roster.dispose);
    await roster.load();
    var current = api.now.add(
      const Duration(hours: 1, minutes: 59, seconds: 58),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanetaryScreen(roster, roster.active!, now: () => current),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extractors'));
    await tester.pumpAndSettle();
    expect(find.text('00:00:02 remaining'), findsOneWidget);
    current = current.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:00:01 remaining'), findsOneWidget);
    current = current.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(' remaining'), findsOneWidget);
    expect(find.text('Expired'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
