import 'dart:convert';

import 'package:eve_capsuleer/character_details.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class _Details extends FakeEsi {
  bool missingShip = false;

  @override
  Future<HomeDetails> homeDetails(Session session) async => (
    balance: 42,
    location: (system: 'Jita', dock: 'Trade Hub', docked: true),
    ship: missingShip ? null : (type: 587, hull: 'Rifter', name: 'Starbird'),
  );
}

void main() {
  testWidgets(
    'a wallet-only pilot can add location and ship from the portrait',
    (tester) async {
      final sso = FakeSso.saved()
        ..wallets.add(1)
        ..assetPilots.add(1)
        ..structurePilots.add(1)
        ..pilotGrants[1] = {PilotAccess.fatigue};
      final roster = CharacterRoster(sso, _Details());
      addTearDown(roster.dispose);
      await roster.load();
      final pilot = roster.active!;
      await tester.pumpWidget(
        MaterialApp(home: CharacterDetails(roster, pilot)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Location and ship access needed'), findsOneWidget);
      expect(find.text('Jita'), findsNothing);
      expect(find.text('Retry location and ship'), findsNothing);
      await tester.tap(find.text('Authorize with EVE'));
      await tester.pumpAndSettle();
      expect(roster.active, pilot);
      expect(roster.hasHome(pilot), isTrue);
      expect(roster.hasWallet(pilot), isTrue);
      expect(roster.hasAssets(pilot), isTrue);
      expect(roster.hasStructures(pilot), isTrue);
      expect(roster.canRead(pilot, PilotAccess.fatigue), isTrue);
      expect(find.text('Authorize with EVE'), findsNothing);
      expect(find.text('Jita'), findsOneWidget);
      expect(find.text('Starbird (Rifter)'), findsOneWidget);
    },
  );

  testWidgets('a temporary ship failure keeps the location and offers retry', (
    tester,
  ) async {
    final sso = FakeSso.saved()
      ..homePilots.add(1)
      ..wallets.add(1);
    final esi = _Details()..missingShip = true;
    final roster = CharacterRoster(sso, esi);
    addTearDown(roster.dispose);
    await roster.load();
    await tester.pumpWidget(
      MaterialApp(home: CharacterDetails(roster, roster.active!)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Jita'), findsOneWidget);
    expect(find.text('Ship unavailable'), findsOneWidget);
    expect(find.text('Authorize with EVE'), findsNothing);
    esi.missingShip = false;
    await tester.tap(find.text('Retry location and ship'));
    await tester.pumpAndSettle();
    expect(find.text('Starbird (Rifter)'), findsOneWidget);
    expect(find.text('Retry location and ship'), findsNothing);
  });

  test(
    'private docks stay pilot-specific and never go to public names',
    () async {
      final sso = FakeSso()
        ..wallets.addAll([1, 2, 3])
        ..homePilots.addAll([1, 2, 3])
        ..structurePilots.addAll([1, 2]);
      var structures = 0;
      final publicIds = <int>[];
      final esi = Esi(
        MockClient((request) async {
          final path = request.url.path;
          if (path == '/universe/names') {
            publicIds.addAll((jsonDecode(request.body) as List).cast<int>());
            return Response(
              '[{"id":456,"name":"Jita"},{"id":587,"name":"Rifter"}]',
              200,
            );
          }
          if (path == '/universe/structures/1000000000001') {
            structures++;
            return structures == 1
                ? Response('{"name":"Blue Sky","solar_system_id":456}', 200)
                : Response('', 403);
          }
          if (path.endsWith('/location')) {
            return Response(
              '{"solar_system_id":456,"structure_id":1000000000001}',
              200,
            );
          }
          if (path.endsWith('/ship')) {
            return Response(
              '{"ship_type_id":587,"ship_name":"  Starbird  "}',
              200,
            );
          }
          return Response('42', 200);
        }),
      );
      final one = await esi.homeDetails(sso.issue(1));
      expect(one.ship?.label, 'Starbird (Rifter)');
      expect(one.location, (system: 'Jita', dock: 'Blue Sky', docked: true));
      for (final id in [2, 3]) {
        final details = await esi.homeDetails(sso.issue(id));
        expect(details.location, (system: 'Jita', dock: null, docked: true));
      }
      expect(structures, 2);
      expect(publicIds, isNot(contains(1000000000001)));
    },
  );

  test(
    'a failed station or hull lookup retains system, ship name and wallet',
    () async {
      final sso = FakeSso()
        ..wallets.add(1)
        ..homePilots.add(1);
      final esi = Esi(
        MockClient((request) async {
          return switch (request.url.path) {
            '/characters/1/location' => Response(
              '{"solar_system_id":456,"station_id":123}',
              200,
            ),
            '/characters/1/ship' => Response(
              '{"ship_type_id":587,"ship_name":"Starbird"}',
              200,
            ),
            '/universe/names' when request.body == '[456]' => Response(
              '[{"id":456,"name":"Jita"}]',
              200,
            ),
            '/characters/1/wallet' => Response('42', 200),
            _ => Response('', 404),
          };
        }),
      );
      final details = await esi.homeDetails(sso.issue(1));
      expect(details.location, (system: 'Jita', dock: null, docked: true));
      expect(details.ship?.label, 'Starbird');
      expect(details.ship?.type, 587);
      expect(details.balance, 42);
      const PilotShip same = (type: 587, hull: 'Rifter', name: 'Rifter');
      expect(same.label, 'Rifter');
    },
  );

  testWidgets(
    'character details separate system, dock and ship and save backgrounds per pilot',
    (tester) async {
      final sso = FakeSso.saved([1, 2])
        ..wallets.addAll([1, 2])
        ..homePilots.addAll([1, 2]);
      final roster = CharacterRoster(sso, _Details());
      addTearDown(roster.dispose);
      await roster.load();
      Future<void> open(int id) async {
        await roster.select(id);
        await tester.pumpWidget(
          MaterialApp(home: CharacterDetails(roster, roster.active!)),
        );
        await tester.pumpAndSettle();
      }

      Future<void> choose(String name) async {
        await tester.tap(find.byTooltip('Character background'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }

      final illustration = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage,
      );
      await open(1);
      expect(find.text('Jita'), findsOneWidget);
      expect(find.text('Trade Hub'), findsOneWidget);
      expect(find.text('Docked'), findsOneWidget);
      expect(find.text('Starbird (Rifter)'), findsOneWidget);
      expect(illustration, findsOneWidget);
      await choose('Plain background');
      expect(illustration, findsNothing);
      await open(2);
      expect(illustration, findsOneWidget);
      await choose('Current ship');
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is NetworkImage &&
              (w.image as NetworkImage).url.endsWith(
                '/types/587/render?size=1024',
              ),
        ),
        findsOneWidget,
      );
      // The test host blocks HTTP, so the illustration is also the error fallback.
      expect(illustration, findsOneWidget);
      await open(1);
      expect(illustration, findsNothing);
      await choose('Ship illustration');
      expect(illustration, findsOneWidget);
    },
  );
}
