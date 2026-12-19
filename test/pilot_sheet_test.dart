import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:eve_capsuleer/pilot_sheet.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class SheetEsi extends FakeEsi {
  bool offline = false;
  bool empty = false;
  @override
  Future<PilotAttributes> attributes(Session session) async => (
    values: {
      'Memory': 20,
      'Willpower': 23,
      'Charisma': 17,
      'Perception': 19,
      'Intelligence': 21,
    },
    remap: DateTime.utc(2025, 6, 1),
    bonus: 2,
    cooldown: DateTime.utc(2025, 8, 1),
  );
  @override
  Future<JumpFatigue> fatigue(Session session) async {
    if (offline) throw StateError('denied');
    return (expiry: DateTime.utc(2020), lastJump: null, updated: null);
  }

  @override
  Future<CloneSheet> clones(Session session) async => (
    home: (id: 601, structure: false),
    lastJump: null,
    lastMove: null,
    clones: empty
        ? <JumpClone>[]
        : <JumpClone>[
            (
              id: 42,
              name: 'Explorer',
              location: (id: 602, structure: true),
              implants: [52],
            ),
          ],
  );
  @override
  Future<List<int>> implants(Session session) async {
    if (offline) throw StateError('offline');
    return empty ? [] : [53];
  }

  @override
  Future<Map<int, int>> publicStructureSystems() async => {602: 3001};
  @override
  Future<Map<int, String>> skillNames(Iterable<int> ids) async {
    if (offline) throw StateError('no names');
    return {
      601: 'Home station A',
      3001: 'System B',
      52: 'Clone implant',
      53: 'Active implant',
    };
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('upgrading and refreshing pilot access preserves existing grants and rejects wrong pilot', () async {
    final sso = FakeSso();
    final roster = CharacterRoster(sso, SheetEsi());
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    final pilot = roster.active!;
    await roster.connectWallet(pilot);
    await roster.connectAssets(pilot);
    await roster.connectPilotSheet(pilot, {PilotAccess.clones});
    await roster.connectPilotSheet(pilot, {PilotAccess.implants});
    expect(roster.hasWallet(pilot), isTrue);
    expect(roster.hasAssets(pilot), isTrue);
    expect(roster.canRead(pilot, PilotAccess.clones), isTrue);
    expect(roster.canRead(pilot, PilotAccess.implants), isTrue);
    sso.next = 2;
    await roster.connectPilotSheet(pilot, {PilotAccess.fatigue});
    expect(roster.error, contains('Pilot 1'));
    expect(roster.canRead(pilot, PilotAccess.fatigue), isFalse);
    await roster.add();
    expect(roster.canRead(roster.active!, PilotAccess.clones), isFalse);
    await expectLater(roster.pilotSheet(pilot), throwsA(isA<SignInFailure>()));
    await roster.select(1);
    expect(roster.canRead(pilot, PilotAccess.clones), isTrue);
  });

  testWidgets(
    'pilot sheet supports optional permissions, separate implant sets and restricted locations',
    (tester) async {
      final sso = FakeSso();
      final esi = SheetEsi();
      final roster = CharacterRoster(sso, esi);
      addTearDown(roster.dispose);
      await tester.pumpWidget(
        MaterialApp(home: MainScreen(characters: roster)),
      );
      await tester.pumpAndSettle();
      await roster.add();
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Pilot 1');
      await tap('Attributes, clones & implants');
      expect(find.text('Memory'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('No jump fatigue'), findsNothing);
      await tap('Choose permissions');
      await tap('Home and jump clones');
      await tap('Active implants');
      await tap('Authorize with EVE');
      expect(find.text('No jump fatigue'), findsOneWidget);
      await tap('Clones');
      expect(find.text('Home station A'), findsOneWidget);
      expect(find.textContaining('System B'), findsOneWidget);
      await tap('Explorer');
      expect(find.text('Clone implant'), findsOneWidget);
      await tap('Implants');
      expect(find.text('Active implant'), findsOneWidget);
      expect(find.text('Clone implant'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('No jump fatigue'), findsOneWidget);
    },
  );

  testWidgets(
    'partial failures are distinct from empty records and retry recovers',
    (tester) async {
      final sso = FakeSso();
      final esi = SheetEsi()..offline = true;
      final roster = CharacterRoster(sso, esi);
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      await roster.connectPilotSheet(roster.active!, PilotAccess.sheet);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PilotSheet(roster, roster.active!))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Jump fatigue unavailable'), findsOneWidget);
      expect(find.text('No jump fatigue'), findsNothing);
      await tester.tap(find.text('Clones'));
      await tester.pumpAndSettle();
      expect(find.text('Station #601'), findsOneWidget);
      await tester.tap(find.text('Explorer'));
      await tester.pumpAndSettle();
      expect(find.text('Implant #52'), findsOneWidget);
      await tester.tap(find.text('Implants'));
      await tester.pumpAndSettle();
      expect(find.text('Active implants unavailable'), findsOneWidget);
      esi.offline = false;
      esi.empty = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No implants installed'), findsOneWidget);
      await tester.tap(find.text('Clones'));
      await tester.pumpAndSettle();
      expect(find.text('No jump clones'), findsOneWidget);
    },
  );
  testWidgets('active fatigue counts down and an expired timer clears', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FatigueSummary(
          Future.value((
            expiry: DateTime.now().add(const Duration(minutes: 3)),
            lastJump: null,
            updated: null,
          )),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('remaining'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: FatigueSummary(
          Future.value((expiry: null, lastJump: null, updated: null)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No jump fatigue'), findsOneWidget);
  });
}
