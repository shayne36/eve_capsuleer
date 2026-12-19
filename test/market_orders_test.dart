import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;

const sell = {
  'order_id': 100,
  'type_id': 34,
  'location_id': 60000001,
  'region_id': 10000001,
  'is_corporation': false,
  'price': 100.25,
  'volume_total': 1000,
  'volume_remain': 50,
  'issued': '2026-12-17T20:15:00Z',
  'duration': 30,
  'range': 'region',
};
final buy = {
  ...sell,
  'order_id': 101,
  'type_id': 35,
  'is_buy_order': true,
  'location_id': 1234567890123,
  'price': 200,
  'duration': 1,
  'escrow': 9900,
  'min_volume': 2,
  'range': '5',
};
final corporate = {
  ...buy,
  'order_id': 102,
  'type_id': 44992,
  'region_id': 19000001,
  'is_corporation': true,
  'price': 800,
};

class _OrdersEsi extends FakeEsi {
  int status = 200, requests = 0;
  bool empty = false, namesUnavailable = false;

  @override
  Future<List<MarketOrder>> orders(Session session) => Esi(
    MockClient((req) async {
      requests++;
      expect(req.url.path, '/characters/1/orders');
      expect(req.headers['Authorization'], 'Bearer temporary');
      return Response(jsonEncode(empty ? [] : [sell, buy, corporate]), status);
    }),
  ).orders(session);

  @override
  Future<Map<int, int>> publicStructureSystems() async => {
    1234567890123: 30000001,
  };

  @override
  Future<Map<int, String>> skillNames(Iterable<int> ids) async {
    expect(ids, isNot(contains(1234567890123)));
    if (namesUnavailable) throw StateError('offline');
    return {
      34: 'Tritanium',
      35: 'Pyerite',
      44992: 'PLEX',
      60000001: 'Station A',
      30000001: 'System B',
    };
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('orders require a verified grant and sort by expiry with omitted sell flags', () async {
    final esi = _OrdersEsi();
    final sso = FakeSso();
    await expectLater(esi.orders(sso.issue(1)), throwsA(isA<SignInFailure>()));
    expect(esi.requests, 0);
    sso.pilotGrants[1] = {PilotAccess.orders};
    final rows = await esi.orders(sso.issue(1));
    expect(rows.last.buy, isFalse);
    expect(rows.last.expires, DateTime.utc(2027, 1, 16, 20, 15));
    expect(rows.first.expires, DateTime.utc(2026, 12, 18, 20, 15));
    esi.status = 403;
    await expectLater(esi.orders(sso.issue(1)), throwsA(isA<SignInFailure>()));
  });

  test(
    'orders stay with the active pilot and preserve pilot sheet permissions',
    () async {
      final sso = FakeSso();
      final roster = CharacterRoster(sso, _OrdersEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      final pilot = roster.active!;
      await roster.connectPilotSheet(pilot, {PilotAccess.implants});
      await roster.connectOrders(pilot);
      expect(sso.pilotGrants[1], {PilotAccess.implants, PilotAccess.orders});
      sso.next = 2;
      await roster.add();
      expect(roster.canRead(roster.active!, PilotAccess.orders), isFalse);
      await expectLater(
        roster.marketOrders(pilot),
        throwsA(isA<SignInFailure>()),
      );
    },
  );

  Future<void> open(WidgetTester tester, _OrdersEsi esi) async {
    final roster = CharacterRoster(FakeSso(), esi);
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tester.tap(find.text('Market Orders'));
    await tester.pumpAndSettle();
    expect(find.text(PilotAccess.orders.scope), findsOneWidget);
    expect(esi.requests, 0);
    await tester.tap(find.text('Authorize with EVE'));
    await tester.pumpAndSettle();
  }

  testWidgets('denied market access offers reconnect and retry', (
    tester,
  ) async {
    final esi = _OrdersEsi()..status = 403;
    await open(tester, esi);
    expect(find.text('Authorize with EVE'), findsOneWidget);
    expect(
      find.text('Reconnect this pilot to restore access.'),
      findsOneWidget,
    );
    esi.status = 200;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Pyerite'), findsOneWidget);
  });

  testWidgets(
    'personal and corporate totals use unfilled units and separate buy and sell',
    (tester) async {
      tester.view.physicalSize = const Size(360, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester, _OrdersEsi());
      expect(find.text('10,000.00 ISK'), findsOneWidget);
      expect(find.textContaining('System B'), findsOneWidget);
      expect(find.text('50 of 1,000 remaining'), findsOneWidget);
      await tester.tap(find.text('Pyerite'));
      await tester.pumpAndSettle();
      expect(find.text('Range · 5 jumps'), findsOneWidget);
      expect(find.text('Escrow · 9,900.00 ISK'), findsOneWidget);
      await tester.tap(find.text('Corporation'));
      await tester.pumpAndSettle();
      expect(find.text('40,000.00 ISK'), findsOneWidget);
      expect(find.text('Global PLEX Market'), findsOneWidget);
      expect(find.text('Sell (0)'), findsOneWidget);
      await tester.tap(find.text('Personal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sell (1)'));
      await tester.pumpAndSettle();
      expect(find.text('5,012.50 ISK'), findsOneWidget);
      expect(find.text('Station A'), findsOneWidget);
    },
  );

  testWidgets(
    'failed request can retry into a confirmed empty result and refresh without names',
    (tester) async {
      final esi = _OrdersEsi()..status = 503;
      await open(tester, esi);
      expect(find.text('No active buy orders.'), findsNothing);
      esi.status = 200;
      esi.empty = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No active buy orders.'), findsOneWidget);
      esi.empty = false;
      esi.namesUnavailable = true;
      await tester.drag(
        find.text('No active buy orders.'),
        const Offset(0, 350),
      );
      await tester.pumpAndSettle();
      expect(find.text('Item #35'), findsOneWidget);
      expect(find.text('Location #1234567890123'), findsOneWidget);
    },
  );
}
