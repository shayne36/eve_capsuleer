import 'dart:async';
import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/queue_tools.dart';
import 'package:eve_capsuleer/skill_plans.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('plans share prerequisite SP and account for partial training', () {
    final steps = planSteps(
      {3301: 2, 3302: 1, 3300: 3},
      [(id: 3300, trained: 0, active: 0, points: 100)],
    );
    expect(steps.map((s) => s.id), [3300, 3301, 3302, 3300]);
    expect(steps.first.remaining, 150);
    expect(steps.last.remaining, 7750);
    expect(
      planSteps({3300: 3}, [(id: 3300, trained: 3, active: 3, points: 8000)]),
      isEmpty,
    );
  });

  test(
    'plan storage preserves named plans and order separately per pilot',
    () async {
      const first = PlanStore(1);
      await first.save({
        'Scout': {3302: 4, 3301: 2},
        'Miner': {3300: 3},
      });
      final saved = await first.load();
      expect(saved['Scout']!.keys, [3302, 3301]);
      expect(saved['Miner'], {3300: 3});
      expect(await const PlanStore(2).load(), isEmpty);
    },
  );

  testWidgets('add a goal, inspect prerequisites and remove it', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SkillPlans(
            pilot: 42,
            name: 'Example',
            skills: [],
            initialSkill: 3301,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Train to level 1'));
    await tester.pumpAndSettle();
    expect(find.text('500 SP remaining'), findsOneWidget);
    expect(find.text('Gunnery'), findsOneWidget);
    expect((await const PlanStore(42).load())['My plan'], {3301: 1});
    await tester.tap(find.byTooltip('Remove goal'));
    await tester.pumpAndSettle();
    expect(find.text('0 SP remaining'), findsOneWidget);
  });

  testWidgets('choose which named plan receives a skill', (tester) async {
    const store = PlanStore(42);
    await store.save({'First': {}, 'Second': {}});
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SkillPlans(
            pilot: 42,
            name: 'Pilot',
            skills: [],
            initialSkill: 3300,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Second'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Train to level 2'));
    await tester.pumpAndSettle();
    final saved = await store.load();
    expect(saved['First'], isEmpty);
    expect(saved['Second'], {3300: 2});
  });

  testWidgets('alert controls keep settings separate from test delivery', (
    tester,
  ) async {
    const channel = MethodChannel('eve_capsuleer/queue');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'test') return {'message': 'Test notification sent.'};
      return {
        'completion': call.arguments['completion'],
        'minutes': call.arguments['minutes'],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final roster = CharacterRoster(FakeSso(), FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: QueueTools(roster))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skill completed'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments['completion'], isTrue);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 hour').last);
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {
      'id': '1',
      'minutes': 60,
      'completion': true,
    });
    await tester.tap(find.text('Send test notification'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'test');
    expect(find.text('Test notification sent.'), findsOneWidget);
  });

  testWidgets('retry a failed Android handoff only until it succeeds', (
    tester,
  ) async {
    const channel = MethodChannel('eve_capsuleer/queue');
    final messenger = tester.binding.defaultBinaryMessenger;
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'sync' && ++attempts == 1) {
        throw PlatformException(code: 'unavailable');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final roster = CharacterRoster(FakeSso.saved(), FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    final published = <int, Future<List<Training>?>>{};
    await syncQueueTools(roster, published: published);
    expect(published, isEmpty);
    await syncQueueTools(roster, published: published);
    await syncQueueTools(roster, published: published);
    expect(attempts, 2);
    expect(published[1], same(roster.training));
  });

  testWidgets(
    'publish all current queues without stale responses or credentials',
    (tester) async {
      const channel = MethodChannel('eve_capsuleer/queue');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final sso = FakeSso();
      final roster = CharacterRoster(sso, FakeEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      final previous = Completer<List<Training>?>();
      roster.training = previous.future;
      final stale = syncQueueTools(roster);
      await tester.pump();
      sso.next = 2;
      await roster.add();
      previous.complete([]);
      await stale;
      expect(calls.where((c) => c.method == 'sync'), isEmpty);
      await syncQueueTools(roster);
      expect(
        calls.where((c) => c.method == 'roster').last.arguments['active'],
        '2',
      );
      final updates = calls.where((c) => c.method == 'sync');
      expect(
        updates.map((c) => c.arguments['id']),
        unorderedEquals(['1', '2']),
      );
      for (final update in updates) {
        final args = update.arguments as Map;
        expect(args.keys, unorderedEquals(['id', 'name', 'queue']));
        expect(jsonDecode(args['queue'] as String)[0]['end'], isNull);
      }
      await roster.remove(2);
      await syncQueueTools(roster);
      expect(calls.where((c) => c.method == 'roster').last.arguments['ids'], [
        '1',
      ]);
    },
  );
}
