import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/fitting_data.dart';
import 'package:eve_capsuleer/main.dart' show MoreScreen;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

const names = {
  1: 'Heron',
  2: 'Probe Launcher',
  3: 'Afterburner',
  4: 'Probe',
  5: 'Warrior II',
  6: 'Nanofiber',
  7: 'Cloak',
};
const sample = {
  'fitting_id': 5000000000,
  'ship_type_id': 1,
  'name': 'Scout, basic',
  'description': 'Exploration',
  'items': [
    {'flag': 'Cargo', 'type_id': 4, 'quantity': 16},
    {'flag': 'HiSlot1', 'type_id': 2, 'quantity': 1},
    {'flag': 'MedSlot0', 'type_id': 3, 'quantity': 1},
    {'flag': 'DroneBay', 'type_id': 5, 'quantity': 3},
    {'flag': 'LoSlot0', 'type_id': 6, 'quantity': 1},
    {'flag': 'HiSlot0', 'type_id': 7, 'quantity': 1},
  ],
};
const eft =
    '[Heron, Scout, basic]\nNanofiber\n\nAfterburner\n\nCloak\nProbe Launcher\n\n\nWarrior II x3\n\n\nProbe x16';

class FittingEsi extends FakeEsi {
  int status = 200;
  int requests = 0;
  List<ShipFit> rows = [ShipFit.fromJson(sample)];
  @override
  Future<List<ShipFit>> fittings(Session session) async {
    requests++;
    if (status == 403) throw const SignInFailure('Reconnect this pilot.');
    if (status != 200) throw StateError('Offline');
    return rows;
  }

  @override
  Future<Map<int, String>> skillNames(Iterable<int> ids) async => {
    for (final id in ids) id: ?names[id],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSso sso;
  late FittingEsi esi;
  late CharacterRoster roster;
  setUp(() async {
    sso = FakeSso.saved([1, 2])
      ..pilotGrants[1] = {PilotAccess.fittings, PilotAccess.mail};
    esi = FittingEsi();
    roster = CharacterRoster(sso, esi);
    await roster.load();
  });
  tearDown(() => roster.dispose());

  test('EVE access is read-only and scoped to the pilot', () async {
    final requests = <Request>[];
    final api = Esi(
      MockClient((request) async {
        requests.add(request);
        return Response(jsonEncode([sample]), 200);
      }),
    );
    await expectLater(
      api.fittings(sso.issue(2)),
      throwsA(isA<SignInFailure>()),
    );
    final fit = (await api.fittings(sso.issue(1))).single;
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/characters/1/fittings');
    expect(fit.id, 5000000000);
    expect(fit.eft(names), eft);
    final one = roster.active!;
    await roster.select(2);
    await expectLater(roster.fittings(one), throwsA(isA<SignInFailure>()));
    expect(esi.requests, 0);
  });

  test('incomplete or unsupported fits never create misleading exports', () {
    final fit = ShipFit.fromJson(sample);
    expect(fit.eft({...names}..remove(2)), isNull);
    final unknown = ShipFit.fromJson({
      ...sample,
      'items': [
        {'type_id': 2, 'flag': 'Invalid', 'quantity': 1},
      ],
    });
    expect(unknown.groups[FitGroup.other]!.single.type, 2);
    expect(unknown.eft(names), isNull);
    expect(FitGroup.forFlag('FighterBay'), FitGroup.fighter);
    expect(FitGroup.forFlag('SubSystemSlot3'), FitGroup.subsystem);
    expect(FitGroup.forFlag('ServiceSlot4'), FitGroup.service);
    expect(FitGroup.forFlag('RigSlot1'), FitGroup.rig);
  });

  test('imports preserve EFT charges and empty slots and stay pilot-specific', () async {
    const text =
        '[Merlin, Test, 2]\n[Empty low slot]\n\nRailgun, Antimatter S /offline';
    final fit = ImportedFit.parse(text.replaceAll('\n', '\r\n'));
    expect(fit.name, 'Test, 2');
    expect(fit.text, text);
    for (final input in [
      '',
      '[Heron]',
      '[,Test]',
      'notes',
      '[A, B]\n[C, D]',
      '[A, B]\n\u0000',
    ]) {
      expect(() => ImportedFit.parse(input), throwsFormatException);
    }
    await const FitStore(1).save([fit]);
    expect(await const FitStore(2).load(), isEmpty);
    expect((await const FitStore(1).load()).single.text, text);
    await const FitStore(1).save([]);
    expect(await const FitStore(1).load(), isEmpty);
  });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tap(tester, 'Fittings');
  }

  testWidgets(
    'searches by module, shows slots, exports exact EFT and hides after switching',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('eve_capsuleer/fittings');
      String? copied, shared;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'share') shared = call.arguments as String;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        messenger.setMockMethodCallHandler(channel, null);
      });
      await open(tester);
      expect(find.text('Heron'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nonexistent');
      await tester.pumpAndSettle();
      expect(find.text('No matching fittings.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'PROBE');
      await tester.pumpAndSettle();
      await tap(tester, 'Scout, basic');
      expect(find.text('Low slots'), findsOneWidget);
      expect(find.text('High slots'), findsOneWidget);
      expect(copied, isNull);
      expect(shared, isNull);
      await tester.tap(find.byTooltip('Copy EFT fitting'));
      await tester.pumpAndSettle();
      expect(copied, eft);
      await tester.tap(find.byTooltip('Share fitting'));
      await tester.pumpAndSettle();
      expect(shared, eft);
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(find.text('Fitting unavailable.'), findsOneWidget);
      expect(find.text('Scout, basic'), findsNothing);
    },
  );

  testWidgets(
    'handles failed refresh, revoked permission, reconnect and empty list',
    (tester) async {
      esi.status = 500;
      await open(tester);
      expect(find.text('Could not load fittings.'), findsOneWidget);
      esi.status = 200;
      await tap(tester, 'Retry');
      expect(find.text('Scout, basic'), findsOneWidget);
      esi.status = 403;
      await tester.tap(find.byTooltip('Refresh fittings'));
      await tester.pumpAndSettle();
      expect(find.text('Scout, basic'), findsNothing);
      expect(find.text('esi-fittings.read_fittings.v1'), findsOneWidget);
      esi.status = 200;
      esi.rows = [];
      await tap(tester, 'Authorize with EVE');
      expect(find.text('No saved fittings for Pilot 1.'), findsOneWidget);
      expect(sso.pilotGrants[1], contains(PilotAccess.mail));
    },
  );

  testWidgets(
    'local import requires explicit paste and save, even without EVE access',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      var reads = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          reads++;
          return {'text': eft};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await roster.select(2);
      await open(tester);
      expect(find.text('Read saved fittings'), findsOneWidget);
      await tap(tester, 'On device');
      await tap(tester, 'Import from clipboard');
      expect(reads, 0);
      await tap(tester, 'Save on device');
      expect(find.textContaining('Start with'), findsOneWidget);
      await tap(tester, 'Paste EFT');
      expect(reads, 1);
      expect(await const FitStore(2).load(), isEmpty);
      await tap(tester, 'Save on device');
      expect((await const FitStore(2).load()).single.text, eft);
      expect(find.text('Scout, basic'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove local fitting'));
      await tester.pumpAndSettle();
      await tap(tester, 'Remove');
      expect(await const FitStore(2).load(), isEmpty);
      expect(esi.requests, 0);
    },
  );
}
