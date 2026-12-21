import 'dart:math' as math;

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/corporation_reports.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:eve_capsuleer/local_date.dart';
import 'package:eve_capsuleer/wallet.dart';
import 'package:eve_capsuleer/skills.dart';
import 'package:eve_capsuleer/skill_level_boxes.dart';
import 'package:eve_capsuleer/training.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;
import 'home_navigation.dart';

class _OfflineNames extends FakeEsi {
  bool offline = true;

  @override
  Future<Map<int, String>> skillNames(Iterable<int> skills) async {
    if (offline) throw StateError('Lookup failed');
    return super.skillNames(skills);
  }
}

class _WalletEsi extends FakeEsi {
  @override
  Future<num> walletBalance(Session session) async => 1234567.8;
  @override
  Future<WalletPage> walletPage(
    Session session,
    WalletFeed feed, {
    int? cursor,
  }) async => (
    entries: [
      (
        id: cursor ?? 1,
        date: DateTime.utc(2026),
        title: feed == WalletFeed.transactions
            ? 'Sold Tritanium'
            : cursor == null
            ? 'Bounty'
            : 'Earlier payment',
        amount: 500,
        balance: feed == WalletFeed.journal ? 1200 : null,
        detail: '',
      ),
    ],
    next: cursor == null ? 2 : null,
  );
}

void main() {
  testWidgets(
    'wallet authorization, older entries, market activity and pilot isolation',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final sso = FakeSso.saved([1, 2]);
      final roster = CharacterRoster(sso, _WalletEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: roster,
              builder: (_, _) => WalletScreen(roster),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Authorize with EVE'));
      await tester.pumpAndSettle();
      expect(find.text('1,234,567.80 ISK'), findsOneWidget);
      expect(find.text('Bounty'), findsOneWidget);
      await tester.tap(find.text('Load older entries'));
      await tester.pumpAndSettle();
      expect(find.text('Earlier payment'), findsOneWidget);
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Sold Tritanium'), findsOneWidget);
      expect(find.text('Bounty'), findsNothing);
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(find.text('Sold Tritanium'), findsNothing);
      expect(find.text('Authorize with EVE'), findsOneWidget);
    },
  );
  testWidgets('switching pilots hides the previous corporation report', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso.saved([2, 1]);
    final roster = CharacterRoster(sso, FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    final corp = await roster.corporations[2];
    await tester.pumpWidget(
      MaterialApp(
        home: CorporationReports(roster, corp!, roster.pilots.toList()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Authorize with EVE'));
    await tester.pumpAndSettle();
    expect(find.text('Private data for Pilot 2'), findsOneWidget);
    await tester.tap(find.text('Pilot 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilot 1').last);
    await tester.pumpAndSettle();
    expect(find.text('Private data for Pilot 2'), findsNothing);
    expect(find.text('Authorize with EVE'), findsOneWidget);
  });
  testWidgets(
    'Home restores both pilots, groups corporations and changes the active pilot',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'eve.characters.v1.test': '[{"id":1,"name":"Pilot 1","refresh":"token1"},{"id":2,"name":"Pilot 2","refresh":"token2"}]',
      });
      final sso = FakeSso()..queuePilots.addAll([1, 2]);
      final roster = CharacterRoster(sso, FakeEsi());
      addTearDown(roster.dispose);
      await tester.pumpWidget(
        MaterialApp(home: MainScreen(characters: roster)),
      );
      await tester.pumpAndSettle();
      expect(find.text('100 SP'), findsOneWidget);
      expect(find.text('200 SP'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      final menu = find.byType(Drawer);
      expect(
        find.descendant(of: menu, matching: find.byType(ListTile)),
        findsNWidgets(6),
      );
      for (final label in [
        'Manage Characters',
        'Database',
        'Routes',
        'Server status',
        'Settings',
        'Copyright and trademarks',
      ]) {
        expect(
          find.descendant(of: menu, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Example Corp'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Refresh pilots'));
      await tester.pumpAndSettle();
      expect(roster.active?.id, 1);
      await tester.tap(find.text('Corporations'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 saved pilots'), findsOneWidget);
      await tester.tap(find.text('Example Corp'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilot 2'));
      await tester.pumpAndSettle();
      expect(roster.active?.id, 2);
      expect(find.byTooltip('Character menu'), findsOneWidget);
      expect(find.text('200 SP'), findsOneWidget);
      expect(find.text('Corporation reports'), findsOneWidget);
      expect(find.text('100 SP'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Characters'));
      await tester.pumpAndSettle();
      expect(find.text('Pilot 1'), findsOneWidget);
      expect(find.text('Pilot 2'), findsOneWidget);
    },
  );

  testWidgets(
    'character details show the tapped pilot and link to their skills',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'eve.characters.v1.test': '[{"id":1,"name":"Pilot 1","refresh":"token1"},{"id":2,"name":"Pilot 2","refresh":"token2"}]',
      });
      final sso = FakeSso()
        ..queuePilots.addAll([1, 2])
        ..wallets.add(2);
      final roster = CharacterRoster(sso, _WalletEsi());
      addTearDown(roster.dispose);
      await tester.pumpWidget(
        MaterialApp(home: MainScreen(characters: roster)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilot 1'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Character menu'), findsOneWidget);
      expect(find.text('100 SP'), findsOneWidget);
      expect(find.text('Wallet balance'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilot 2'));
      await tester.pumpAndSettle();
      expect(find.text('Pilot 2'), findsOneWidget);
      expect(find.text('Example Corp [EX]'), findsOneWidget);
      expect(find.text('200 SP'), findsOneWidget);
      expect(find.text('1,234,567.80 ISK'), findsOneWidget);
      expect(find.textContaining('Training queue (1)'), findsOneWidget);
      await tester.tap(find.text('200 SP'));
      await tester.pumpAndSettle();
      expect(find.text('20 SP unallocated'), findsOneWidget);
      expect(find.text('Database'), findsNothing);
      expect(find.text('Routes'), findsOneWidget);
      await tester.tap(find.byTooltip('Character menu'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(Drawer), matching: find.text('Skills')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('200 SP total'), findsOneWidget);
      expect(roster.active?.id, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('20 SP unallocated'), findsOneWidget);
      await tester.tap(find.text('Wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Journal'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Training'));
      await tester.pumpAndSettle();
      expect(find.text('Training queue'), findsOneWidget);
      expect(find.text('Unscheduled'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Character menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Corporations'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 saved pilots'), findsOneWidget);
      expect(roster.active?.id, 2);
    },
  );
  testWidgets(
    'phone shortcuts scroll and return to the pilot from assets, plans and alerts',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({
        'eve.characters.v1.test':
            '[{"id":1,"name":"Pilot 1","refresh":"token1"}]',
      });
      final roster = CharacterRoster(FakeSso()..queuePilots.add(1), FakeEsi());
      addTearDown(roster.dispose);
      await tester.pumpWidget(
        MaterialApp(home: MainScreen(characters: roster)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilot 1'));
      await tester.pumpAndSettle();
      expect(find.text('Alerts').hitTestable(), findsNothing);
      for (final (label, title) in [
        ('Assets', 'Authorize with EVE'),
        ('Plans', 'Skill plans'),
        ('Alerts', 'Queue alerts & widget'),
        ('Market', 'Market Orders'),
        ('Contracts', 'Contracts'),
        ('Industry', 'Industry'),
      ]) {
        if (label == 'Plans') {
          await tester.drag(find.text('Training'), const Offset(-260, 0));
          await tester.pumpAndSettle();
        }
        if (['Alerts', 'Market', 'Contracts', 'Industry'].contains(label)) {
          await tester.ensureVisible(find.text(label));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(title), findsWidgets);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byTooltip('Character menu'), findsOneWidget);
        expect(roster.active?.id, 1);
      }
    },
  );
  testWidgets('Home separates thousands in a saved pilot’s SP total', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso()
      ..next = 3277323
      ..wallets.add(3277323);
    final roster = CharacterRoster(sso, _WalletEsi());
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    await roster.add();
    await tester.pumpAndSettle();
    final points = tester.getRect(find.text('327,732,300 SP'));
    final wallet = tester.getRect(find.text('1,234,567.80 ISK'));
    expect(points.bottom, lessThanOrEqualTo(wallet.top));
    expect(points.left, wallet.left);
  });

  test('Only SP within the next level contributes to the sweep', () {
    double progress(int id, int level, int sp) =>
        nextLevelProgress((id: id, trained: level, active: level, points: sp));
    expect(progress(3300, 0, 125), 0.5);
    expect(progress(3300, 3, 8000), 0);
    expect(progress(11207, 3, 48000), 0);
    expect(progress(11207, 3, 159765), 0.5);
    expect(progress(3300, 5, 256000), 0);
    expect(progress(-1, 1, 400), 0);
  });

  testWidgets('Only the next box fills counterclockwise from noon', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SkillLevelBoxes(3, progress: 0.25)),
      ),
    );
    final boxes = find.descendant(
      of: find.byType(SkillLevelBoxes),
      matching: find.byType(DecoratedBox),
    );
    for (var i = 0; i < 5; i++) {
      final sweep = find.descendant(
        of: boxes.at(i),
        matching: find.byType(CustomPaint),
      );
      expect(sweep, i == 3 ? findsOneWidget : findsNothing);
      if (i == 3) {
        expect(
          sweep,
          paints..arc(
            startAngle: -math.pi / 2,
            sweepAngle: -math.pi / 2,
            useCenter: true,
            color: Colors.cyanAccent,
          ),
        );
      }
    }
    expect(
      find.bySemanticsLabel('Trained level 3 of 5, 25.0% toward level 4'),
      findsOneWidget,
    );
  });

  testWidgets('Five boxes fill left to right for levels zero through five', (
    tester,
  ) async {
    for (var level = 0; level <= 5; level++) {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SkillLevelBoxes(level))),
      );
      expect(
        find.bySemanticsLabel('Trained level $level of 5'),
        findsOneWidget,
      );
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(SkillLevelBoxes),
          matching: find.byType(DecoratedBox),
        ),
      );
      final decorations = boxes.map((box) => box.decoration as BoxDecoration);
      expect(decorations.map((box) => box.color), [
        ...List.filled(level, Colors.cyanAccent),
        ...List.filled(5 - level, Colors.transparent),
      ]);
      expect(decorations.every((box) => box.border != null), isTrue);
    }
  });

  test(
    'trainable checks all active prerequisites and excludes maxed skills',
    () {
      final pilot = PilotSkills([
        (id: 3300, trained: 5, active: 5, points: 256000),
        (id: 3301, trained: 3, active: 2, points: 8000),
        (id: 3302, trained: 3, active: 3, points: 8000),
        (id: 3303, trained: 0, active: 0, points: 0),
      ]);
      final available = pilot.select(SkillView.trainable).map((s) => s.id);
      expect(available, containsAll([3302, 3303, 3305]));
      for (final id in [3300, 3301, 3304]) {
        expect(available, isNot(contains(id)));
      }
      expect(pilot.select(SkillView.trained).length, 3);
      expect(pilot.missing(3304), ['Small Hybrid Turret 3']);
      expect(
        pilot.select(SkillView.all).where((s) => s.id == 3300).single.points,
        256000,
      );
    },
  );

  testWidgets('switch views while searching untrained skills', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    await tester.openDemoSkills();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hybrid Turret');
    await tester.pumpAndSettle();
    expect(find.text('No matching skills.'), findsOneWidget);
    Future<void> select(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -280));
      await tester.pumpAndSettle();
    }

    await select('Can train');
    expect(find.text('Small Hybrid Turret'), findsOneWidget);
    expect(find.text('Medium Hybrid Turret'), findsNothing);
    await select('All skills');
    expect(find.text('Medium Hybrid Turret'), findsOneWidget);
    expect(find.textContaining('Requires Small Hybrid Turret 3'), findsWidgets);
    await select('Trained');
    expect(find.text('No matching skills.'), findsOneWidget);
  });

  testWidgets('empty, completed and upcoming queue states', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(FakeSso(), FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    Future<void> showQueue(List<Training> queue) async {
      roster.training = Future.value(queue);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TrainingCard(roster))),
      );
      await tester.pumpAndSettle();
    }

    final now = DateTime.now().toUtc();
    final past = (
      id: 1,
      level: 2,
      position: 0,
      startSp: null,
      endSp: null,
      start: now.subtract(const Duration(hours: 2)),
      finish: now.subtract(const Duration(hours: 1)),
    );
    await showQueue([]);
    expect(find.text('Training queue is empty'), findsOneWidget);
    await showQueue([past]);
    expect(find.text('Training complete'), findsOneWidget);
    await showQueue([
      past,
      (
        id: 2,
        level: 3,
        position: 1,
        startSp: null,
        endSp: null,
        start: now.add(const Duration(hours: 1)),
        finish: now.add(const Duration(hours: 2)),
      ),
    ]);
    expect(find.textContaining('Starts in'), findsOneWidget);
    expect(find.textContaining('remaining'), findsOneWidget);
    expect(find.textContaining('Ends '), findsOneWidget);
    expect(
      tester.widget<SkillLevelBoxes>(find.byType(SkillLevelBoxes)).training,
      isFalse,
    );
    expect(find.textContaining('Test skill 2'), findsOneWidget);
    expect(find.textContaining('Test skill 1'), findsNothing);
  });

  testWidgets('compact training shows local times and expands the queue', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(FakeSso(), FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    await roster.add();
    final now = DateTime.now().toUtc();
    final finish = now.add(const Duration(hours: 1));
    final end = now.add(const Duration(days: 3));
    roster.training = Future.value([
      (
        id: 1,
        level: 3,
        position: 0,
        startSp: null,
        endSp: null,
        start: now.subtract(const Duration(hours: 1)),
        finish: finish,
      ),
      (
        id: 2,
        level: 4,
        position: 1,
        startSp: null,
        endSp: null,
        start: finish,
        finish: end,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TrainingCard(roster, compact: true))),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Ends ${TimeMode.local.completion(finish)}\n'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Queue ends ${TimeMode.local.completion(end)}'),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('Training queue (2)'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Ends ${TimeMode.local.completion(end)}\n'),
      findsOneWidget,
    );
    expect(find.textContaining('remaining'), findsNWidgets(3));
    expect(find.textContaining('Test skill 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Only the active target pulses for repeated levels of one skill',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final roster = CharacterRoster(FakeSso(), FakeEsi());
      addTearDown(roster.dispose);
      await roster.load();
      await roster.add();
      final now = DateTime.now().toUtc();
      roster.training = Future.value([
        (
          id: 1,
          level: 3,
          position: 0,
          startSp: null,
          endSp: null,
          start: now.subtract(const Duration(hours: 1)),
          finish: now.add(const Duration(hours: 1)),
        ),
        (
          id: 1,
          level: 4,
          position: 1,
          startSp: null,
          endSp: null,
          start: now.add(const Duration(hours: 1)),
          finish: now.add(const Duration(hours: 2)),
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TrainingCard(roster))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Training queue (2)'));
      await tester.pumpAndSettle();
      final boxes = find.byType(SkillLevelBoxes);
      final rows = tester.widgetList<SkillLevelBoxes>(boxes).toList();
      expect(rows.map((r) => r.level), [2, 2]);
      expect(rows.map((r) => r.target), [3, 4]);
      expect(rows.map((r) => r.training), [true, false]);
      final cells = find.descendant(
        of: boxes.first,
        matching: find.byType(DecoratedBox),
      );
      final pulse = find.descendant(
        of: cells.at(2),
        matching: find.byType(AnimatedOpacity),
      );
      expect(
        find.descendant(of: boxes, matching: find.byType(AnimatedOpacity)),
        findsOneWidget,
      );
      final initial = tester.widget<AnimatedOpacity>(pulse).opacity;
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<AnimatedOpacity>(pulse).opacity, isNot(initial));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<AnimatedOpacity>(pulse).opacity, initial);
    },
  );

  test('training time is bounded and countdown spans days', () {
    final start = DateTime.utc(2026, 12, 18);
    final item = (
      id: 1,
      level: 3,
      position: 0,
      startSp: null,
      endSp: null,
      start: start,
      finish: start.add(const Duration(hours: 2)),
    );
    expect(trainingProgress(item, start.subtract(const Duration(hours: 1))), 0);
    expect(trainingProgress(item, start.add(const Duration(hours: 1))), 0.5);
    expect(trainingProgress(item, start.add(const Duration(hours: 3))), 1);
    expect(countdown(const Duration(hours: 62, seconds: 4)), '2d 14:00:04');
  });

  test('training uses partial SP and each skill’s primary and secondary attributes', () {
    final start = DateTime.utc(2026);
    Training level(int hours) => (
      id: 3300,
      level: 3,
      position: 0,
      start: start,
      finish: start.add(Duration(hours: hours)),
      startSp: 5900,
      endSp: 8000,
    );
    const attributes = {'Perception': 25, 'Willpower': 20};
    final halfway = start.add(const Duration(minutes: 30));
    expect(
      trainingStats(level(1), halfway, attributes, null),
      '1,050 SP left (2,100 SP/hr)',
    );
    expect(trainingRate(level(2), attributes), 1050);
    expect(trainingRate(level(1), null), isNull);
    expect(
      remainingSp(level(1), start.subtract(const Duration(days: 1)), null),
      2100,
    );
    expect(remainingSp(level(1), level(1).finish!, null), 0);
  });

  test('later levels only count SP above the previous threshold', () {
    final item = (
      id: 3300,
      level: 3,
      position: 1,
      start: null,
      finish: null,
      startSp: null,
      endSp: null,
    );
    const skill = (id: 3300, trained: 1, active: 1, points: 500);
    expect(remainingSp(item, DateTime.utc(2026), skill), 8000 - 1415);
    expect(remainingSp(item, DateTime.utc(2026), null), isNull);
  });

  test('completion shows the UTC date and a multi-day countdown', () {
    final finish = DateTime.parse('2026-12-31T19:05:04-05:00');
    expect(
      trainingCompletion(TimeMode.eve, finish, DateTime.utc(2026, 12, 30)),
      'Ends Fri 1 Jan 2027 00:05:04 UTC\n2d 00:05:04 remaining',
    );
  });

  testWidgets('demo queue expands to show upcoming levels', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    await tester.openDemoSkills();
    await tester.pumpAndSettle();
    expect(find.textContaining('remaining'), findsOneWidget);
    await tester.tap(find.text('Training queue (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Queue finishes in'), findsOneWidget);
    expect(find.textContaining('SP left (1,800 SP/hr)'), findsNWidgets(2));
    expect(find.textContaining('28,800 SP left'), findsOneWidget);
    expect(
      find.textContaining('Power Grid Management · Level 4'),
      findsOneWidget,
    );
  });

  testWidgets('one sign-in automatically shows training on both tabs', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(FakeSso(), FakeEsi());
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.openHomeDestination('Manage Characters');
    expect(find.byType(CheckboxListTile), findsNothing);
    await tap(find.byType(TextButton));
    await tester.pageBack();
    await tester.pumpAndSettle();
    for (final tab in ['Home', 'Skills']) {
      if (tab == 'Skills') await tester.openPilotTool('Pilot 1', tab);
      expect(find.text('Training paused or unscheduled'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SkillLevelBoxes),
          matching: find.byType(AnimatedOpacity),
        ),
        findsNothing,
      );
      expect(find.textContaining('Test skill 1 · Level 3'), findsOneWidget);
      expect(find.textContaining('remaining'), findsNothing);
    }
  });

  testWidgets('existing skills-only pilot can reconnect once from Home', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'eve.characters.v1.test':
          '[{"id":1,"name":"Pilot 1","refresh":"token1"}]',
    });
    final sso = FakeSso();
    final roster = CharacterRoster(sso, FakeEsi());
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    expect(find.text('100 SP'), findsOneWidget);
    sso.next = 2;
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(roster.active?.id, 1);
    expect(find.textContaining('Select Pilot 1'), findsOneWidget);
    sso.next = 1;
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Training paused or unscheduled'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(roster.pilots.length, 1);
    final restored = CharacterRoster(sso, FakeEsi());
    addTearDown(restored.dispose);
    await restored.load();
    expect((await restored.training)!.single.id, 1);
  });

  testWidgets('Name lookup can fail and retry without losing SP', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final esi = _OfflineNames();
    final roster = CharacterRoster(FakeSso(), esi);
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    await roster.add();
    await tester.pumpAndSettle();
    await tester.openPilotTool('Pilot 1', 'Skills');
    await tester.pumpAndSettle();
    expect(find.text('Skill #1'), findsOneWidget);
    expect(find.textContaining('100 SP total'), findsOneWidget);
    esi.offline = false;
    await tester.tap(find.textContaining('Retry lookup'));
    await tester.pumpAndSettle();
    expect(find.text('Test skill 1'), findsOneWidget);
  });

  testWidgets('Categories expand and show totals for filtered skills', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    await tester.openDemoSkills();
    await tester.pumpAndSettle();
    expect(find.text('2 skills · 476,000 SP'), findsOneWidget);
    expect(find.text('Advanced Weapon Upgrades'), findsNothing);
    await tester.ensureVisible(find.text('Engineering'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engineering'));
    await tester.pumpAndSettle();
    expect(find.text('Advanced Weapon Upgrades'), findsOneWidget);
    expect(find.text('Power Grid Management'), findsOneWidget);
    expect(find.text('468,000 SP (1,800 SP/hr)'), findsOneWidget);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'engineering');
    await tester.pumpAndSettle();
    expect(find.text('Gunnery'), findsNothing);
    expect(find.text('Power Grid Management'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '11207');
    await tester.pumpAndSettle();
    expect(find.text('1 skill · 468,000 SP'), findsOneWidget);
    expect(find.text('Power Grid Management'), findsNothing);
  });

  testWidgets('Search shows counts and levels only on individual skills', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    await tester.openDemoSkills();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'GUN');
    await tester.pumpAndSettle();
    expect(find.text('Gunnery'), findsNWidgets(2));
    expect(find.text('256,000 SP (1,800 SP/hr)'), findsOneWidget);
    expect(find.text('Advanced Weapon Upgrades'), findsNothing);
    expect(find.textContaining('Trained level'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('1 of 3 skills'), findsOneWidget);
    expect(find.text('Level 5'), findsNothing);
    expect(
      tester.widget<SkillLevelBoxes>(find.byType(SkillLevelBoxes).last).level,
      5,
    );
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3 skills'), findsOneWidget);
  });

  testWidgets('Demo, Home drawer and configured EVE login button', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    expect(find.text('Demo Capsuleer'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.openHomeDestination('Manage Characters');
    await tester.pumpAndSettle();
    expect(find.textContaining('EVE_CLIENT_ID'), findsNothing);
    expect(find.textContaining('corporation reports'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byType(TextButton)).enabled, isTrue);
  });

  testWidgets('Missing client ID shows setup instructions', (tester) async {
    final client = http.Client();
    addTearDown(client.close);
    final roster = CharacterRoster(EveSso(client, clientId: ''), Esi(client));
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    await tester.openHomeDestination('Manage Characters');
    await tester.pumpAndSettle();
    expect(find.textContaining('EVE_CLIENT_ID'), findsOneWidget);
    expect(
      find.textContaining('eveauth-capsuleer://sso/callback'),
      findsOneWidget,
    );
  });

  testWidgets('Manage pilots and keep sample data separate', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso();
    final characters = CharacterRoster(sso, FakeEsi());
    await tester.pumpWidget(
      MaterialApp(home: MainScreen(characters: characters)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.openHomeDestination('Manage Characters');
    await tap(find.byType(TextButton));
    sso.next = 2;
    await tap(find.byType(TextButton));
    await tap(find.text('Pilot 1'));
    expect(characters.active?.id, 1);
    await tap(find.byTooltip('Remove Pilot 2'));
    await tap(find.text('Remove'));
    expect(find.text('Pilot 2'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Pilot 1'), findsOneWidget);
    expect(find.text('100 SP'), findsOneWidget);
    expect(find.text('4.82 Billion ISK'), findsNothing);
    await tester.openPilotTool('Pilot 1', 'Skills');
    expect(find.text('Test skill 1'), findsOneWidget);
    expect(find.textContaining('Active level 1'), findsOneWidget);
    expect(find.text('Gunnery'), findsNothing);
    await tap(find.byTooltip('Refresh skills'));
    expect(find.text('Test skill 1'), findsOneWidget);
  });
}
