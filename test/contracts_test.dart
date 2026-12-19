import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/contract.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

const offer = {
  'contract_id': 10,
  'type': 'item_exchange',
  'status': 'outstanding',
  'availability': 'public',
  'issuer_id': 1,
  'issuer_corporation_id': 7,
  'for_corporation': false,
  'acceptor_id': 0,
  'assignee_id': 0,
  'date_issued': '2026-12-15T12:30:00Z',
  'date_expired': '2026-12-22T12:30:00Z',
  'price': 1250000.25,
  'title': 'Mineral trade',
};
final job = {
  ...offer,
  'contract_id': 11,
  'type': 'courier',
  'status': 'in_progress',
  'title': 'Delivery',
  'date_issued': '2026-12-13T11:30:00Z',
  'date_accepted': '2026-12-14T10:30:00Z',
  'days_to_complete': 4,
  'for_corporation': true,
  'start_location_id': 60000001,
  'end_location_id': 60000002,
  'acceptor_id': 50,
  'price': 0,
  'reward': 200000,
  'collateral': 1000000,
};
final past = {
  ...offer,
  'contract_id': 12,
  'date_issued': '2026-12-12T11:30:00Z',
  'status': 'finished',
  'title': 'Finished job',
  'price': 2000000,
};

class _Api extends FakeEsi {
  int status = 200, itemCalls = 0;
  final pages = <int>[];
  bool empty = false, offlineNames = false;
  late final api = Esi(
    MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer temporary');
      if (request.url.path == '/characters/1/contracts/10/items') {
        itemCalls++;
        return Response(
          jsonEncode([
            {'type_id': 34, 'is_included': true, 'quantity': 1000},
            {
              'type_id': 35,
              'is_included': false,
              'quantity': 1,
              'raw_quantity': -2,
            },
          ]),
          200,
        );
      }
      expect(request.url.path, '/characters/1/contracts');
      final page = int.parse(request.url.queryParameters['page']!);
      pages.add(page);
      if (empty) return Response('[]', 200);
      return Response(
        jsonEncode(page == 1 ? [offer, job] : [job, past]),
        page == 1 ? 200 : status,
        headers: {'X-Pages': '2'},
      );
    }),
  );

  @override
  Future<List<EveContract>> contracts(Session session) =>
      api.contracts(session);
  @override
  Future<List<ContractItem>> contractItems(Session session, int id) =>
      api.contractItems(session, id);
  @override
  Future<Map<int, String>> skillNames(Iterable<int> ids) async {
    if (offlineNames) throw StateError('offline');
    return {
      7: 'Company',
      50: 'Hauler',
      60000001: 'Alpha',
      60000002: 'Beta',
      34: 'Minerals',
      35: 'Blueprint',
    };
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('contracts verify access, load every page, deduplicate and sort by delivery deadline', () async {
    final sso = FakeSso();
    final api = _Api();
    await expectLater(
      api.contracts(sso.issue(1)),
      throwsA(isA<SignInFailure>()),
    );
    await expectLater(
      api.contractItems(sso.issue(1), 10),
      throwsA(isA<SignInFailure>()),
    );
    expect(api.pages, isEmpty);
    expect(api.itemCalls, 0);
    sso.pilotGrants[1] = {PilotAccess.contracts};
    final rows = await api.contracts(sso.issue(1));
    expect(api.pages, [1, 2]);
    expect(rows.length, 3);
    rows.sort(ContractSort.deadline.compare);
    expect(rows.map((r) => r.id), [11, 10, 12]);
    expect(rows.first.deadline, DateTime.utc(2026, 12, 18, 10, 30));
    expect(rows.last.deadline, isNull);
    rows.sort(ContractSort.price.compare);
    expect(rows.map((r) => r.id), [12, 10, 11]);
    rows.sort(ContractSort.reward.compare);
    expect(rows.first.id, 11);
    rows.sort(ContractSort.oldest.compare);
    expect(rows.map((r) => r.id), [12, 11, 10]);
    api.status = 403;
    await expectLater(
      api.contracts(sso.issue(1)),
      throwsA(isA<SignInFailure>()),
    );
  });

  test(
    'contracts preserve market access and stay with the authorized pilot',
    () async {
      final sso = FakeSso();
      final roster = CharacterRoster(sso, _Api());
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      final pilot = roster.active!;
      await roster.connectOrders(pilot);
      sso.next = 2;
      await roster.connectContracts(pilot);
      expect(roster.error, contains('Select Pilot 1'));
      expect(roster.canRead(pilot, PilotAccess.contracts), isFalse);
      sso.next = 1;
      await roster.connectContracts(pilot);
      expect(sso.pilotGrants[1], {PilotAccess.orders, PilotAccess.contracts});
      sso.next = 2;
      await roster.add();
      await expectLater(roster.contracts(pilot), throwsA(isA<SignInFailure>()));
      await expectLater(
        roster.contractItems(roster.active!, 10),
        throwsA(isA<SignInFailure>()),
      );
    },
  );

  Future<void> open(WidgetTester tester, _Api api) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final roster = CharacterRoster(FakeSso(), api);
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tester.tap(find.text('Contracts'));
    await tester.pumpAndSettle();
    expect(find.text(PilotAccess.contracts.scope), findsOneWidget);
    expect(api.pages, isEmpty);
    await tester.tap(find.text('Authorize with EVE'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'sorting, status filters, route, financial terms and on-demand item details',
    (tester) async {
      final api = _Api();
      await open(tester, api);
      expect(find.text('3 contracts'), findsOneWidget);
      expect(find.text('Price · 1,250,000.25 ISK'), findsOneWidget);
      double y(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(y('Mineral trade'), lessThan(y('Delivery')));
      await tester.tap(find.text('Newest first'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deadline first'));
      await tester.pumpAndSettle();
      expect(y('Delivery'), lessThan(y('Mineral trade')));
      await tester.tap(find.text('Current'));
      await tester.pumpAndSettle();
      expect(find.text('Mineral trade'), findsNothing);
      expect(find.text('Alpha → Beta'), findsOneWidget);
      await tester.tap(find.text('Delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Accepted by Hauler'), findsOneWidget);
      expect(find.text('Collateral · 1,000,000.00 ISK'), findsOneWidget);
      await tester.tap(find.text('Outstanding').first);
      await tester.pumpAndSettle();
      expect(find.text('Delivery'), findsNothing);
      expect(find.text('Finished job'), findsNothing);
      await tester.tap(find.text('Mineral trade'));
      await tester.pumpAndSettle();
      expect(api.itemCalls, 0);
      await tester.tap(find.text('View items'));
      await tester.pumpAndSettle();
      expect(api.itemCalls, 1);
      expect(find.text('Offered by issuer'), findsOneWidget);
      expect(find.text('Requested by issuer'), findsOneWidget);
      expect(find.text('Blueprint (copy)'), findsOneWidget);
      expect(find.text('× 1,000'), findsOneWidget);
    },
  );

  testWidgets(
    'failed second page, empty results, pull to refresh and missing names',
    (tester) async {
      final api = _Api()..status = 503;
      await open(tester, api);
      expect(find.text('Could not load contracts.'), findsOneWidget);
      expect(find.text('Mineral trade'), findsNothing);
      api.empty = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No contracts in this view.'), findsOneWidget);
      api.empty = false;
      api.status = 200;
      api.offlineNames = true;
      await tester.drag(
        find.text('No contracts in this view.'),
        const Offset(0, 370),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Station #60000001 → Station #60000002'),
        findsOneWidget,
      );
      expect(find.text('From #7'), findsOneWidget);
    },
  );
}
