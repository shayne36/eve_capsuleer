import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/local_date.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:eve_capsuleer/time_settings.dart';
import 'package:eve_capsuleer/wallet_history.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'home_navigation.dart';

void main() {
  const channel = MethodChannel('eve_capsuleer/time');
  test(
    'EVE time crosses the local year boundary without changing instants',
    () {
      final date = DateTime.parse('2026-12-31T19:05:04-05:00');
      expect(TimeMode.eve.timestamp(date.toLocal()), '2027-01-01  00:05 UTC');
      expect(TimeMode.eve.schedule(date), 'Fri 1 Jan 00:05 UTC');
      expect(TimeMode.eve.clock(date, seconds: true), '00:05:04');
      expect(TimeMode.local.clock(DateTime(2026, 12, 31, 19, 5)), '19:05');
      expect(TimeMode.local.convert(date).isAtSameMomentAs(date), isTrue);
    },
  );
  test('wallet days follow the selected calendar across UTC midnight', () {
    WalletEntry entry(int id, DateTime date) => (
      id: id,
      date: date,
      amount: 100,
      balance: id * 100,
      title: 'Payment',
      detail: '',
    );
    final rows = [
      entry(1, DateTime.utc(2026, 12, 31, 23, 59)),
      entry(2, DateTime.utc(2027, 1, 1, 0, 1)),
    ];
    final eve = walletDays(rows, mode: TimeMode.eve);
    expect(eve.map((d) => d.date), [
      DateTime.utc(2026, 12, 31),
      DateTime.utc(2027),
    ]);
    final local = walletDays(rows, mode: TimeMode.local);
    final dates = rows.map((r) {
      final d = r.date.toLocal();
      return DateTime.utc(d.year, d.month, d.day);
    }).toSet();
    expect(local.map((d) => d.date), dates.toList());
    expect(local.last.lastBalance?.balance, 200);
    expect(local.fold<num>(0, (sum, day) => sum + day.income), 200);
  });

  testWidgets(
    'Home menu opens both clocks, writes once and restores EVE time after restart',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var eve = false;
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'set') eve = call.arguments as bool;
        return eve;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> tap(String label) async {
        if (label == 'Settings') {
          await tester.scrollUntilVisible(find.text(label), 120);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const EveCapsuleer());
      await tester.pumpAndSettle();
      await tester.openHomeDestination('Settings');
      expect(find.text('Local time'), findsOneWidget);
      await tap('EVE time (UTC)');
      await tap('EVE time (UTC)');
      expect(eve, isTrue);
      expect(calls, ['get', 'set']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.openDemoSkills();
      expect(find.textContaining(' UTC'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const EveCapsuleer());
      await tester.pumpAndSettle();
      await tester.openDemoSkills();
      expect(find.textContaining(' UTC'), findsWidgets);
      expect(calls, ['get', 'set', 'get']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.openHomeDestination('Settings');
      await tap('Local time');
      expect(eve, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.openDemoSkills();
      expect(find.textContaining(' UTC'), findsNothing);
    },
  );

  testWidgets('failed save keeps previous selection and permits retry', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var fail = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'get') return false;
      if (fail) throw PlatformException(code: 'unavailable');
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const TimePreferences(
        child: MaterialApp(home: Scaffold(body: TimeSettings())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('EVE time (UTC)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(
      tester.widget<TimeScope>(find.byType(TimeScope)).mode,
      TimeMode.local,
    );
    fail = false;
    await tester.tap(find.text('EVE time (UTC)'));
    await tester.pumpAndSettle();
    expect(tester.widget<TimeScope>(find.byType(TimeScope)).mode, TimeMode.eve);
  });
}
