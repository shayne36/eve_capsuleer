import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/industry_data.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

const job = {
  'job_id': 10,
  'activity_id': 1,
  'blueprint_type_id': 100,
  'product_type_id': 101,
  'station_id': 60000001,
  'status': 'active',
  'start_date': '2026-12-10T00:00:00Z',
  'end_date': '2026-12-20T00:00:00Z',
  'runs': 3,
  'cost': 12345.67,
};
const ore = {
  'date': '2026-12-15',
  'type_id': 123,
  'solar_system_id': 30000001,
  'quantity': 1200,
};

class _IndustryApi extends FakeEsi {
  int jobStatus = 200, pageStatus = 200;
  bool offline = false, empty = false;
  int jobs = 0, stations = 0;
  final pages = <int>[];
  late final api = Esi(
    MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer temporary');
      final query = request.url.queryParameters;
      if (request.url.path == '/characters/1/industry/jobs') {
        jobs++;
        expect(query['include_completed'], 'true');
        return Response(
          jsonEncode(
            empty
                ? []
                : [
                    {
                      ...job,
                      'job_id': 12,
                      'activity_id': 8,
                      'status': 'delivered',
                      'successful_runs': 2,
                      'probability': 0.57,
                    },
                    job,
                    {
                      ...job,
                      'job_id': 11,
                      'activity_id': 4,
                      'status': 'ready',
                      'product_type_id': null,
                    },
                  ],
          ),
          jobStatus,
        );
      }
      expect(request.url.path, '/characters/1/mining');
      final page = int.parse(query['page']!);
      pages.add(page);
      if (empty) return Response('[]', 200);
      if (page == 1) {
        return Response(
          jsonEncode([
            ore,
            {...ore, 'type_id': 124, 'quantity': 200},
          ]),
          200,
          headers: {'X-Pages': '2'},
        );
      }
      return Response(
        jsonEncode([
          {...ore, 'date': '2026-12-16', 'solar_system_id': 30000002},
        ]),
        pageStatus,
      );
    }),
  );
  @override
  Future<List<IndustryJob>> industryJobs(Session session) =>
      api.industryJobs(session);
  @override
  Future<List<MiningEntry>> miningLedger(Session session) =>
      api.miningLedger(session);
  @override
  Future<Map<int, String>> skillNames(Iterable<int> ids) async {
    if (ids.contains(60000001)) stations++;
    if (offline) throw StateError('Offline');
    return {
      100: 'Ship blueprint',
      101: 'Ship',
      123: 'Veldspar',
      124: 'Scordite',
      30000001: 'Jita',
      30000002: 'Amarr',
      60000001: 'Factory Station',
    };
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('job progress clamps to scheduled dates and freezes at pause', () {
    final running = IndustryJob.fromJson(job);
    expect(running.progress(DateTime.utc(2026, 12, 1)), 0);
    expect(running.progress(DateTime.utc(2026, 12, 15)), 0.5);
    expect(running.progress(DateTime.utc(2027)), 1);
    final paused = IndustryJob.fromJson({
      ...job,
      'status': 'paused',
      'pause_date': '2026-12-12T00:00:00Z',
    });
    expect(paused.progress(DateTime.utc(2027)), 0.2);
    expect(paused.open, isTrue);
  });

  test(
    'industry grants are checked independently and stay with the saved pilot',
    () async {
      final sso = FakeSso.saved([1, 2]);
      final api = _IndustryApi();
      final roster = CharacterRoster(sso, api);
      addTearDown(roster.dispose);
      await roster.load();
      final pilot = roster.active!;
      await roster.connectOrders(pilot);
      await expectLater(
        api.industryJobs(sso.issue(1)),
        throwsA(isA<SignInFailure>()),
      );
      await expectLater(
        api.miningLedger(sso.issue(1)),
        throwsA(isA<SignInFailure>()),
      );
      expect(api.jobs, 0);
      expect(api.pages, isEmpty);
      await roster.connectIndustry(pilot);
      expect(sso.pilotGrants[1], {PilotAccess.orders, ...PilotAccess.industry});
      await roster.select(2);
      await expectLater(
        roster.industryJobs(pilot),
        throwsA(isA<SignInFailure>()),
      );
      await expectLater(
        roster.miningLedger(roster.active!),
        throwsA(isA<SignInFailure>()),
      );
    },
  );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    _IndustryApi api, {
    bool saved = true,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final roster = CharacterRoster(saved ? FakeSso.saved() : FakeSso(), api);
    addTearDown(roster.dispose);
    await roster.load();
    if (!saved) await roster.add();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tap(tester, 'Industry');
    if (saved) {
      expect(find.text(PilotAccess.jobs.scope), findsOneWidget);
      expect(find.text(PilotAccess.mining.scope), findsOneWidget);
      expect(api.jobs, 0);
      await tap(tester, 'Authorize with EVE');
    }
    expect(find.text('Jobs'), findsOneWidget);
  }

  testWidgets(
    'open work, delivery, job details and history with optional names',
    (tester) async {
      final api = _IndustryApi();
      await open(tester, api);
      expect(find.text('Open (2)'), findsOneWidget);
      expect(
        find.text('Material efficiency research · Ready for delivery'),
        findsOneWidget,
      );
      expect(find.text('Manufacturing · Active'), findsOneWidget);
      expect(api.stations, 0);
      await tap(tester, 'Ship');
      expect(find.text('Factory Station'), findsOneWidget);
      expect(find.text('Installation cost · 12,345.67 ISK'), findsOneWidget);
      await tap(tester, 'History (1)');
      await tap(tester, 'Ship');
      expect(find.text('Invention · Delivered'), findsOneWidget);
      expect(find.text('Successful runs · 2'), findsOneWidget);
      expect(find.text('Success chance · 57.0%'), findsOneWidget);
      expect(api.stations, 1);
    },
  );

  testWidgets(
    'new pilots can group every mining page by date and material without reconnecting',
    (tester) async {
      final api = _IndustryApi();
      await open(tester, api, saved: false);
      await tap(tester, 'Mining');
      expect(api.pages, [1, 2]);
      expect(find.text('2,600 units mined'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('2026-12-16')).dy,
        lessThan(tester.getTopLeft(find.text('2026-12-15')).dy),
      );
      await tap(tester, '2026-12-15');
      expect(find.text('Jita'), findsNWidgets(2));
      await tap(tester, 'By material');
      expect(find.text('2,400 units'), findsOneWidget);
      await tap(tester, 'Veldspar');
      expect(find.text('Amarr'), findsOneWidget);
      expect(find.text('Jita'), findsOneWidget);
    },
  );

  testWidgets(
    'denied jobs and failed second page recover independently without partial totals',
    (tester) async {
      final api = _IndustryApi()
        ..jobStatus = 403
        ..pageStatus = 503;
      await open(tester, api, saved: false);
      expect(find.text('Authorize with EVE'), findsOneWidget);
      await tap(tester, 'Mining');
      expect(find.text('Could not load this report.'), findsOneWidget);
      expect(find.textContaining('units mined'), findsNothing);
      api.pageStatus = 200;
      api.offline = true;
      await tap(tester, 'Retry');
      await tap(tester, 'By material');
      expect(find.text('Material #123'), findsOneWidget);
      await tap(tester, 'Jobs');
      api.jobStatus = 200;
      await tap(tester, 'Retry');
      expect(find.text('Blueprint #100'), findsWidgets);
      await tap(tester, 'Mining');
      expect(find.text('2,600 units mined'), findsOneWidget);
    },
  );

  testWidgets('empty reports can refresh and load new records', (tester) async {
    final api = _IndustryApi()..empty = true;
    await open(tester, api, saved: false);
    expect(find.text('No open industry jobs.'), findsOneWidget);
    await tap(tester, 'Mining');
    expect(find.text('No mining recorded.'), findsOneWidget);
    api.empty = false;
    await tester.drag(find.text('No mining recorded.'), const Offset(0, 360));
    await tester.pumpAndSettle();
    expect(find.text('2,600 units mined'), findsOneWidget);
  });
}
