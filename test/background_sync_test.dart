import 'dart:async';
import 'dart:convert';

import 'package:eve_capsuleer/background_sync.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;

class _Queues extends FakeEsi {
  int sheets = 0;
  final offline = <int>{};
  final empty = <int>{};
  Completer<void>? hold;

  @override
  Future<SkillSheet> skills(Session session) {
    sheets++;
    return super.skills(session);
  }

  @override
  Future<List<Training>> queue(Session session) async {
    await hold?.future;
    if (offline.contains(session.id)) throw StateError('offline');
    if (empty.contains(session.id)) return [];
    return super.queue(session);
  }
}

void main() {
  const channel = MethodChannel('eve_capsuleer/background');
  test('startup waits for the worker before reading secure storage', () async {
    final gate = Completer<void>();
    final sso = FakeSso.saved([1])..queuePilots.add(2);
    final roster = CharacterRoster(sso, _Queues());
    addTearDown(roster.dispose);
    final opening = roster.load(beforeRead: gate.future);
    expect(roster.busy, isTrue);
    expect(await queueBatch(roster), {'busy': true});
    FakeSso.saved([2]);
    gate.complete();
    await opening;
    expect(roster.active!.id, 2);
    expect(roster.busy, isFalse);
  });

  test(
    'a stopped job skips remaining pilots and releases the roster',
    () async {
      final esi = _Queues()..hold = Completer();
      final roster = CharacterRoster(FakeSso.saved([1, 2]), esi);
      addTearDown(roster.dispose);
      await roster.load(queuesOnly: true);
      final task = roster.refreshQueues();
      await Future<void>.delayed(Duration.zero);
      roster.cancelQueueSync();
      esi.hold!.complete();
      expect(await task, isNull);
      expect(esi.sheets, 1);
      expect(roster.busy, isFalse);
      expect(roster.syncingQueues, isFalse);
    },
  );

  test('cold sync keeps pilot order and distinguishes empty, offline and missing scope', () async {
    final sso = FakeSso.saved([3, 1, 2, 4])..queuePilots.remove(2);
    final esi = _Queues()
      ..offline.add(3)
      ..empty.add(1);
    final roster = CharacterRoster(sso, esi);
    addTearDown(roster.dispose);
    await roster.load(queuesOnly: true);
    final batch = await queueBatch(roster, headless: true);
    expect(batch['total'], 4);
    final updates = batch['queues'] as List<Map<String, String>>;
    expect(updates.map((row) => row['id']), ['1', '4']);
    expect(updates.first['queue'], '[]');
    expect(jsonEncode(batch), isNot(contains('token')));
    expect(esi.sheets, 0);
    expect(roster.pilots.map((p) => p.id), [3, 1, 2, 4]);
    final saved = await const FlutterSecureStorage().read(
      key: 'eve.characters.v1.test',
    );
    expect((jsonDecode(saved!) as List).first['id'], 3);
  });

  test(
    'live sync avoids overlapping refreshes and retains failed queues',
    () async {
      final esi = _Queues();
      final roster = CharacterRoster(FakeSso.saved([1, 2]), esi);
      addTearDown(roster.dispose);
      await roster.load();
      final first = roster.training;
      final originalTime = roster.lastUpdated[1] = DateTime.utc(2026);
      esi.offline.add(1);
      esi.empty.add(2);
      esi.hold = Completer();
      final task = queueBatch(roster);
      expect(await queueBatch(roster), {'busy': true});
      esi.hold!.complete();
      await task;
      expect(roster.training, same(first));
      expect(roster.lastUpdated[1], originalTime);
      expect(await roster.summaries[2]!.queue, isEmpty);
      expect(roster.active!.id, 1);
      esi.offline.clear();
      await queueBatch(roster);
      expect(roster.training, isNot(same(first)));
      expect(roster.lastUpdated[1], isNot(originalTime));
      expect(roster.busy, isFalse);
    },
  );

  testWidgets(
    'interval and Wi-Fi controls persist together and show partial sync',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final data = <String, dynamic>{
        'pilots': 2,
        'minutes': 60,
        'wifiOnly': false,
        'scheduled': true,
        'lastAttempt': 1000000,
        'updated': 1,
        'total': 2,
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'configure') {
          data.addAll(Map<String, dynamic>.from(call.arguments as Map));
        }
        return data;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SyncSettings())),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('1 of 2 pilots updated'), findsOneWidget);
      await tester.tap(find.text('1 hour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 minutes').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wi-Fi only'));
      await tester.pumpAndSettle();
      expect(data['minutes'], 30);
      expect(data['wifiOnly'], isTrue);
    },
  );
}
