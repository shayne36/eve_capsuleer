import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:eve_capsuleer/assets.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/item_catalog.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;
import 'home_navigation.dart';

const items = <Asset>[
  (
    id: 100,
    type: 1,
    quantity: 1,
    location: 6001,
    kind: 'station',
    flag: 'Hangar',
    copy: false,
  ),
  (
    id: 101,
    type: 2,
    quantity: 1,
    location: 100,
    kind: 'item',
    flag: 'Cargo',
    copy: false,
  ),
  (
    id: 102,
    type: 34,
    quantity: 12345,
    location: 101,
    kind: 'item',
    flag: 'Cargo',
    copy: false,
  ),
  (
    id: 103,
    type: 3,
    quantity: 1,
    location: 90123,
    kind: 'item',
    flag: 'Hangar',
    copy: true,
  ),
];
const names = {
  6001: 'Station Alpha',
  1: 'Frigate',
  2: 'Crate',
  34: 'Tritanium',
};

class InventoryEsi extends FakeEsi {
  bool interrupted = false;
  final directory = <int, int>{90124: 30000142};
  @override
  Future<({String name, int? system})?> structureInfo(
    Session session,
    int id,
  ) async {
    if (interrupted) throw StateError('Rate limited');
    return id == 90123 ? (name: 'Test citadel', system: 6001) : null;
  }

  @override
  Future<Map<int, int>> publicStructureSystems() async => directory;
  InventoryEsi([this.data = items]);
  final List<Asset> data;
  final ids = <int>{};
  int downloads = 0;
  @override
  Future<List<Asset>> assets(
    Session session, {
    bool Function(int, int)? onPage,
  }) async {
    downloads++;
    return data;
  }

  @override
  Future<Map<int, String>> skillNames(Iterable<int> input) async {
    ids.addAll(input);
    return {...names, 30000142: 'Jita', 30002187: 'Amarr'};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('large inventories resolve bundled types locally and only send public locations and unknown types', () async {
    final catalog = await ItemCatalog.load();
    final types = catalog.byId.keys.take(5000).toList();
    const unknown = 99999999;
    final stacks = List<Asset>.generate(
      100000,
      (i) => (
        id: 1000000 + i,
        type: i == 99999 ? unknown : types[i % types.length],
        quantity: 1,
        location: i == 99999 ? 9999999999 : 60000000 + i % 1000,
        kind: i == 99999 ? 'item' : 'station',
        flag: 'Hangar',
        copy: false,
      ),
    );
    final batches = <List<int>>[];
    final api = Esi(
      MockClient((request) async {
        final ids = List<int>.from(jsonDecode(request.body));
        batches.add(ids);
        return http.Response(
          jsonEncode([
            for (final id in ids) {'id': id, 'name': 'ESI $id'},
          ]),
          200,
        );
      }),
    );
    final result = await inventoryNames(api, stacks);
    expect(batches.length, 2);
    expect(
      batches.expand((b) => b),
      unorderedEquals([unknown, for (var i = 0; i < 1000; i++) 60000000 + i]),
    );
    expect(result.missing, isFalse);
    expect(result.names[types.first], catalog.byId[types.first]!.name);
    expect(result.names[unknown], 'ESI $unknown');
    expect(result.names.length, 6001);
    final offline = Esi(MockClient((_) async => http.Response('', 503)));
    final partial = await inventoryNames(offline, stacks);
    expect(partial.missing, isTrue);
    expect(partial.names.length, 5000);
  });

  test('category lookup uses item type and leaves gaps uncategorized', () {
    expect(assetCategory(587), 'Ship');
    expect(assetCategory(34), 'Material');
    expect(assetCategory(1), 'Uncategorized');
    expect(assetCategory(99999999), 'Uncategorized');
  });

  testWidgets(
    'category view preserves locations, nested paths and search without downloading assets again',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = InventoryEsi([
        ...items,
        (
          id: 104,
          type: 34,
          quantity: 567,
          location: 90124,
          kind: 'item',
          flag: 'Hangar',
          copy: false,
        ),
      ]);
      final roster = CharacterRoster(FakeSso.saved()..assetPilots.add(1), api);
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsScreen(roster))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Categories'));
      await tester.pumpAndSettle();
      expect(find.text('Uncategorized'), findsOneWidget);
      expect(find.text('Tritanium'), findsNothing);
      await tester.tap(find.text('Material'));
      await tester.pumpAndSettle();
      expect(find.text('Tritanium'), findsNWidgets(2));
      expect(
        find.textContaining('Station Alpha\nFrigate › Crate › Cargo'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Jita · Location #90124 · Last known system'),
        findsOneWidget,
      );
      for (final query in ['material', 'jita', 'tritanium']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('Tritanium'), findsNWidgets(query == 'jita' ? 1 : 2));
      }
      await tester.tap(find.text('Locations'));
      await tester.pumpAndSettle();
      expect(find.text('Station Alpha'), findsOneWidget);
      expect(find.text('Tritanium'), findsNWidgets(2));
      expect(api.downloads, 1);
    },
  );
  testWidgets(
    'new locations on refresh get system labels even when private lookups stop',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final sso = FakeSso()
        ..assetPilots.add(1)
        ..structurePilots.add(1);
      final data = [items.last];
      final esi = InventoryEsi(data);
      final roster = CharacterRoster(sso, esi);
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsScreen(roster))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Test citadel'), findsOneWidget);
      esi.interrupted = true;
      esi.directory[90125] = 30002187;
      for (final id in [90124, 90125, 90126]) {
        data.add((
          id: id + 100,
          type: 34,
          quantity: 2,
          location: id,
          kind: 'item',
          flag: 'Hangar',
          copy: false,
        ));
      }
      await tester.tap(find.byTooltip('Refresh assets'));
      await tester.pumpAndSettle();
      expect(find.text('Jita · Location #90124'), findsOneWidget);
      expect(find.text('Amarr · Location #90125'), findsOneWidget);
      expect(find.text('Location #90126'), findsOneWidget);
      expect(find.text('Station Alpha · Location #90123'), findsOneWidget);
      esi.interrupted = false;
      await tester.tap(find.byTooltip('Refresh assets'));
      await tester.pumpAndSettle();
      expect(find.text('Test citadel'), findsOneWidget);
      expect(find.text('Jita · Location #90124'), findsOneWidget);
      expect(find.text('Amarr · Location #90125'), findsOneWidget);
    },
  );
  test(
    'systems learned from EVE are scoped to the pilot and cleared on removal',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final sso = FakeSso()
        ..assetPilots.addAll([1, 2])
        ..structurePilots.addAll([1, 2]);
      final roster = CharacterRoster(sso, InventoryEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      final pilot = roster.active!;
      await roster.structureName(pilot, 90123);
      expect(await roster.lastKnownSystems(pilot, {90123}), {
        90123: 'Station Alpha',
      });
      sso.next = 2;
      await roster.add();
      expect(await roster.lastKnownSystems(roster.active!, {90123}), isEmpty);
      await roster.remove(1);
      sso.next = 1;
      await roster.add();
      expect(await roster.lastKnownSystems(pilot, {90123}), isEmpty);
    },
  );
  test(
    'public directory is cached and receives no private identifiers',
    () async {
      var calls = 0;
      final esi = Esi(
        MockClient((request) async {
          calls++;
          expect(
            request.url.toString(),
            'https://data.everef.net/structures/structures-latest.v2.json',
          );
          expect(request.headers.containsKey('Authorization'), isFalse);
          expect(request.body, isEmpty);
          return http.Response(
            '{"90124":{"structure_id":90124,"solar_system_id":30000142},"99":{"structure_id":66,"solar_system_id":30000142}}',
            200,
          );
        }),
      );
      expect(await esi.publicStructureSystems(), {90124: 30000142});
      await esi.publicStructureSystems();
      expect(calls, 1);
    },
  );
  testWidgets('Assets waits for an ongoing roster refresh before loading', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(
      FakeSso()..assetPilots.add(1),
      InventoryEsi(),
    );
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    roster.busy = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: roster,
            builder: (_, _) => AssetsScreen(roster),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Reconnect'), findsNothing);
    roster.busy = false;
    await roster.refreshHome();
    await tester.pumpAndSettle();
    expect(find.text('Station Alpha'), findsOneWidget);
  });
  testWidgets('resolve accessible locations while retaining restricted IDs', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso.saved([1, 2])..assetPilots.addAll([1, 2]);
    final roster = CharacterRoster(
      sso,
      InventoryEsi([
        items.last,
        (
          id: 104,
          type: 34,
          quantity: 2,
          location: 90124,
          kind: 'item',
          flag: 'Hangar',
          copy: false,
        ),
      ]),
    );
    addTearDown(roster.dispose);
    await roster.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: roster,
            builder: (_, _) => AssetsScreen(roster),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Jita · Location #90124'), findsOneWidget);
    await tester.tap(find.text('Resolve locations'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Authorize with EVE'));
    await tester.pumpAndSettle();
    expect(find.text('Test citadel'), findsOneWidget);
    expect(find.text('Jita · Location #90124'), findsOneWidget);
    expect(find.textContaining('Last known system'), findsOneWidget);
    await roster.select(2);
    await tester.pumpAndSettle();
    expect(find.text('Test citadel'), findsNothing);
    expect(find.text('Location #90123'), findsOneWidget);
  });
  test(
    'public name lookup covers 1,500 locations in separate batches',
    () async {
      final batches = <int>[];
      final esi = Esi(
        MockClient((request) async {
          expect(request.url.path, '/universe/names');
          expect(request.headers.containsKey('Authorization'), isFalse);
          final ids = jsonDecode(request.body) as List;
          batches.add(ids.length);
          return http.Response(
            jsonEncode([
              for (final id in ids) {'id': id, 'name': 'Station $id'},
            ]),
            200,
          );
        }),
      );
      final locations = List.generate(1500, (i) => 7000 + i);
      final resolved = await esi.skillNames(locations);
      expect(resolved.length, 1500);
      expect(resolved[8499], 'Station 8499');
      await esi.skillNames(locations);
      expect(batches, [1000, 500]);
    },
  );
  testWidgets(
    'a packed hangar builds only visible rows and searches after scrolling',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final data = List<Asset>.generate(
        1500,
        (i) => (
          id: i + 1000,
          type: i == 1499 ? 34 : 1,
          quantity: 1,
          location: 6001,
          kind: 'station',
          flag: 'Hangar',
          copy: false,
        ),
      );
      final roster = CharacterRoster(
        FakeSso()..assetPilots.add(1),
        InventoryEsi(data),
      );
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AssetsScreen(roster))),
      );
      await tester.pumpAndSettle();
      expect(find.text('1,500 stacks · 1 location'), findsOneWidget);
      expect(find.byType(ListTile).evaluate().length, lessThan(30));
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.text('Station Alpha'), findsNothing);
      await tester.enterText(find.byType(TextField), 'frig');
      await tester.enterText(find.byType(TextField), 'tritanium');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('Tritanium'), findsOneWidget);
      expect(find.text('Frigate'), findsNothing);
    },
  );
  test('100,000 stacks across 1,000 locations support full search and cancellation', () async {
    final session = (FakeSso()..assetPilots.add(1)).issue(1);
    final esi = Esi(
      MockClient((request) async {
        final page = int.parse(request.url.queryParameters['page']!);
        final body = List.generate(1000, (index) {
          final i = (page - 1) * 1000 + index;
          return {
            'item_id': 1000000 + i,
            'type_id': i == 99999 ? 34 : 1,
            'quantity': 1,
            'location_id': 6001 + i % 1000,
            'location_type': 'station',
            'location_flag': 'Hangar',
            'is_singleton': false,
          };
        });
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'X-Pages': '100'},
        );
      }),
    );
    var received = 0;
    final data = await esi.assets(
      session,
      onPage: (page, total) {
        expect(total, 100);
        expect(page, ++received);
        return true;
      },
    );
    expect(received, 100);
    final groups = await prepareInventory(data, {
      ...names,
      for (var id = 6001; id <= 7000; id++) id: 'Station $id',
    });
    expect(groups.length, 1000);
    expect(groups.every((g) => g.lines.length == 100), isTrue);
    final found = await searchInventory(groups, 'tritanium', () => false);
    expect(found.single.lines.single.name, 'Tritanium');
    expect(found.single.id, 7000);
    final category = await searchInventory(
      groups,
      'material',
      () => false,
      byCategory: true,
    );
    expect(category.single.lines.single.name, 'Tritanium');
    expect(found.single.place, groups.last.place);
    final cancelled = await searchInventory(groups, 'hangar', () => true);
    expect(cancelled, isEmpty);
    expect(
      (await searchInventory(
        groups,
        'station 7000',
        () => false,
      )).single.lines.length,
      100,
    );
  });
  testWidgets('search reaches the last of 1,500 collapsed locations', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final data = List<Asset>.generate(
      1500,
      (i) => (
        id: 100000 + i,
        type: i == 1499 ? 34 : 1,
        quantity: 1,
        location: 7000 + i,
        kind: 'station',
        flag: 'Hangar',
        copy: false,
      ),
    );
    final roster = CharacterRoster(
      FakeSso()..assetPilots.add(1),
      InventoryEsi(data),
    );
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AssetsScreen(roster))),
    );
    await tester.pumpAndSettle();
    expect(find.text('1,500 stacks · 1,500 locations'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    expect(find.text('Station #8499'), findsNothing);
    for (final term in ['8499', 'tritanium']) {
      await tester.enterText(find.byType(TextField), term);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('Station #8499'), findsOneWidget);
      expect(find.text('Tritanium'), findsOneWidget);
      expect(find.text('1 stack · 1 location'), findsOneWidget);
    }
  });
  test(
    'nested assets stay with the ship and unresolved locations remain usable',
    () {
      final groups = groupAssets(items.reversed.toList(), names);
      expect(groups.length, 2);
      final station = groups.singleWhere((g) => g.id == 6001);
      expect(
        station.lines.singleWhere((l) => l.name == 'Tritanium').path,
        'Frigate › Crate › Cargo',
      );
      final other = groups.singleWhere((g) => g.id == 90123);
      expect(other.place, 'Location #90123');
      expect(other.lines.single.name, 'Type #3');
      expect(other.lines.single.path, contains('Blueprint copy'));
    },
  );
  testWidgets('authorize, expand, search and switch active inventory', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso.saved([1, 2]);
    final esi = InventoryEsi();
    final roster = CharacterRoster(sso, esi);
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    await tester.openPilotTool('Pilot 1', 'Assets');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Authorize with EVE'));
    await tester.pumpAndSettle();
    expect(esi.ids, unorderedEquals([1, 2, 3, 34, 6001]));
    expect(find.text('Tritanium'), findsNothing);
    await tester.tap(find.text('Station Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('× 12,345'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tritan');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Tritanium'), findsOneWidget);
    expect(find.text('Location #90123'), findsNothing);
    await roster.select(2);
    await tester.pumpAndSettle();
    expect(find.text('Tritanium'), findsNothing);
    expect(find.text('The active pilot changed.'), findsOneWidget);
  });
}
