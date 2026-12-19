import 'package:eve_capsuleer/assets.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/item_catalog.dart';
import 'package:eve_capsuleer/item_database.dart';
import 'package:eve_capsuleer/main.dart' show MoreScreen;
import 'package:eve_capsuleer/skill_level_boxes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'assets_test.dart' show InventoryEsi, items;
import 'characters_test.dart' show FakeEsi, FakeSso;

class PilotEsi extends FakeEsi {
  @override
  Future<SkillSheet> skills(Session session) async => (
    total: 100,
    unallocated: 0,
    skills: [
      if (session.id == 2) (id: 3329, trained: 3, active: 0, points: 16000),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ItemCatalog catalog;
  setUpAll(() async => catalog = await ItemCatalog.load());

  test(
    'published catalog supports name, numeric ID, group and category searches',
    () {
      expect(catalog.byId.length, greaterThan(25000));
      expect(catalog.categories['Ship']!.length, greaterThan(400));
      expect(catalog.search('  rIFTER  ').first.id, 587);
      expect(catalog.search('587').first.name, 'Rifter');
      expect(
        catalog.search('control  damage', category: 'Module').map((e) => e.id),
        contains(2048),
      );
      expect(
        catalog.search('rifter', category: 'Ship', group: 'Frigate').first.name,
        'Rifter',
      );
      expect(
        catalog.search('rifter', category: 'Ship', group: 'Battleship'),
        isEmpty,
      );
      expect(catalog.search('not_a_real_name'), isEmpty);
    },
  );

  test(
    'Rifter has base resistances, slots, traits and direct prerequisites',
    () {
      final info = catalog.details(catalog.byId[587]!);
      expect(info.sections['Fitting']!['Rig Slots'], '3');
      expect(info.sections['Fitting']!['High Slots'], '3');
      expect(
        info.sections['Structure']!['Structure EM Damage Resistance'],
        '33%',
      );
      expect(info.sections['Speed and Travel']!['Ship Warp Speed'], '5 AU/s');
      expect(info.sections['Capacitor']!['Capacitor Recharge time'], '125 s');
      expect(info.requirements, {3329: 1});
      expect(info.traits['Minmatar Frigate per level'], isNotEmpty);
      expect(info.description, contains('Rifter'));
      expect(
        catalog.details(catalog.byId[34]!).sections['General']!['Volume'],
        '0.01 m³',
      );
      expect(
        catalog
            .details(catalog.byId[2048]!)
            .sections['Shield']!['Shield EM Damage Resistance'],
        '12.5%',
      );
      expect(catalog.details(catalog.byId.values.last), isA<ItemDetails>());
    },
  );

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'More allows signed-out browsing, search and returning to results',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final roster = CharacterRoster(FakeSso(), FakeEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MoreScreen(roster))),
      );
      await tap(tester, 'Database');
      await tap(tester, 'Ship');
      await tester.enterText(find.byType(TextField), 'rifter');
      await tester.pump(const Duration(milliseconds: 200));
      await tap(tester, 'Rifter');
      expect(find.text('Type ID 587'), findsOneWidget);
      await tap(tester, 'Attributes');
      expect(find.text('High Slots'), findsOneWidget);
      await tap(tester, 'Skills');
      expect(find.text('Minmatar Frigate'), findsOneWidget);
      expect(find.text('Add to skill plan'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('rifter'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('All groups'), findsOneWidget);
      await tap(tester, 'All groups');
      expect(find.textContaining('Ship ·'), findsWidgets);
    },
  );

  testWidgets('an asset opens its public type and returns to the same list', (
    tester,
  ) async {
    final roster = CharacterRoster(
      FakeSso.saved()..assetPilots.add(1),
      InventoryEsi(items),
    );
    addTearDown(roster.dispose);
    await roster.load();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsScreen(roster))),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Categories');
    await tap(tester, 'Material');
    await tap(tester, 'Tritanium');
    expect(find.text('Type ID 34'), findsOneWidget);
    expect(find.text('0.01 m³'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Tritanium'), findsOneWidget);
  });

  testWidgets(
    'ship detail compares trained and active skills, opens local plans',
    (tester) async {
      final roster = CharacterRoster(FakeSso.saved([1, 2]), PilotEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(home: ItemDatabase(roster, type: 587)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Skills');
      expect(
        tester.widget<SkillLevelBoxes>(find.byType(SkillLevelBoxes)).level,
        0,
      );
      await tap(tester, 'Add to skill plan');
      expect(find.text('Train to level 1'), findsOneWidget);
      await tap(tester, 'Train to level 1');
      expect(find.text('Train to level 1'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SkillLevelBoxes>(find.byType(SkillLevelBoxes)).level,
        3,
      );
      expect(find.text('Active level 0'), findsOneWidget);
      expect(find.text('Add to skill plan'), findsNothing);
    },
  );
}
