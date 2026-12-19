import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/wallet.dart';
import 'package:eve_capsuleer/wallet_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;

WalletEntry row(int id, int day, num? amount, num? balance) => (
  id: id,
  date: DateTime.utc(2026, 12, day, 10),
  title: 'Entry $id',
  amount: amount,
  balance: balance,
  detail: '',
);

class _Ledger extends FakeEsi {
  final pages = <int>[];
  bool offline = false;
  bool empty = false;
  @override
  Future<num> walletBalance(Session session) async => 1550;
  @override
  Future<WalletPage> walletPage(
    Session session,
    WalletFeed feed, {
    int? cursor,
  }) async {
    if (feed == WalletFeed.transactions) {
      return (entries: <WalletEntry>[], next: null);
    }
    pages.add(cursor ?? 1);
    if (empty) return (entries: <WalletEntry>[], next: null);
    if (cursor == null) {
      return (entries: [row(4, 18, 100, 1550), row(3, 18, -50, 1450)], next: 2);
    }
    if (offline) throw StateError('page failed');
    return (
      entries: [
        row(3, 18, -50, 1450),
        row(2, 18, 500, 1500),
        row(1, 16, 1000, 1000),
      ],
      next: null,
    );
  }
}

void main() {
  test('UTC days use latest available balance, higher ID on ties and flag missing amounts', () {
    final days = walletDays([
      row(2, 16, 10, 50),
      row(3, 16, -5, 45),
      row(1, 16, 40, 40),
      row(4, 16, 1, null),
      row(5, 17, null, null),
    ]);
    expect(days.first.lastBalance?.balance, 45);
    expect(days.first.income, 51);
    expect(days.first.spending, 5);
    expect(days.last.complete, isFalse);
    expect(days.last.lastBalance, isNull);
  });

  Future<void> show(WidgetTester tester, _Ledger api) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(FakeSso(), api);
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: WalletScreen(roster))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'history reuses journal pages, deduplicates entries and exposes daily balances',
    (tester) async {
      final api = _Ledger();
      await show(tester, api);
      expect(api.pages, [1, 2]);
      expect(find.text('Last reported balance · 2026-12-18'), findsOneWidget);
      expect(find.text('Income  600.00 ISK'), findsOneWidget);
      expect(find.text('Spending  50.00 ISK'), findsOneWidget);
      await tester.tap(find.text('2026-12-16 · 1 entry'));
      await tester.pumpAndSettle();
      expect(find.text('Last reported balance · 2026-12-16'), findsOneWidget);
      final chart = find.descendant(
        of: find.byType(WalletHistory),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.size.height == 128,
        ),
      );
      await tester.tapAt(
        tester.getRect(chart).centerRight - const Offset(8, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Last reported balance · 2026-12-18'), findsOneWidget);
      await tester.drag(chart, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(find.text('Last reported balance · 2026-12-16'), findsOneWidget);
      await tester.tap(find.text('Journal'));
      await tester.pumpAndSettle();
      expect(api.pages, [1, 2]);
      expect(find.text('Entry 3'), findsOneWidget);
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('No market transactions'), findsOneWidget);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(api.pages, [1, 2, 1, 2]);
    },
  );

  testWidgets(
    'unavailable older page does not produce partial totals and can retry',
    (tester) async {
      final api = _Ledger()..offline = true;
      await show(tester, api);
      expect(find.byType(WalletHistory), findsNothing);
      api.offline = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Income  600.00 ISK'), findsOneWidget);
      expect(api.pages, [1, 2, 1, 2]);
    },
  );

  testWidgets('empty journal and single day have distinct history views', (
    tester,
  ) async {
    await show(tester, _Ledger()..empty = true);
    expect(
      find.text('No journal activity in the last 30 days.'),
      findsOneWidget,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WalletHistory(walletDays([row(1, 18, 0, 0)]))),
      ),
    );
    expect(find.text('One day with a reported balance'), findsOneWidget);
    expect(find.text('0.00 ISK'), findsOneWidget);
  });
}
