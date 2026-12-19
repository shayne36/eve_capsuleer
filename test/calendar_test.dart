import 'dart:convert';

import 'package:eve_capsuleer/background_sync.dart';
import 'package:eve_capsuleer/calendar.dart';
import 'package:eve_capsuleer/calendar_data.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/local_date.dart';
import 'package:eve_capsuleer/main.dart' show MoreScreen;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

Map<String, dynamic> event(int id) => {
  'event_id': id,
  'title': 'Fleet $id',
  'event_date': DateTime.utc(2031, 12, 29 + id, 0, 5).toIso8601String(),
  'event_response': id == 2 ? 'declined' : 'accepted',
};

class CalendarEsi extends FakeEsi {
  final requests = <Request>[];
  int status = 200;
  bool repeat = false, empty = false, paging = false;
  late final api = Esi(
    MockClient((request) async {
      requests.add(request);
      final cursor = request.url.queryParameters['from_event'];
      final Object data = switch (request.url.path) {
        '/characters/1/calendar/1' => {
          'event_id': 1,
          'title': 'Fleet 1',
          'owner_name': 'Test organizer',
          'response': 'accepted',
          'date': '2031-12-30T00:05:00Z',
          'duration': 90,
          'text': '<b>Bring frigates</b>',
        },
        '/characters/1/calendar' when empty => [],
        '/characters/1/calendar' when repeat || (paging && cursor == null) => [
          for (int i = 1; i <= 50; i++) event(i),
        ],
        '/characters/1/calendar' when cursor == '50' => [event(50), event(51)],
        '/characters/1/calendar' => [event(2), event(1), event(3)],
        _ => throw StateError('Unexpected calendar endpoint'),
      };
      return Response.bytes(utf8.encode(jsonEncode(data)), status);
    }),
  );

  @override
  Future<List<CalendarEvent>> calendar(Session session) =>
      api.calendar(session);
  @override
  Future<CalendarDetail> calendarDetail(Session session, int id) =>
      api.calendarDetail(session, id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CalendarEsi esi;
  late CharacterRoster roster;
  final calls = <MethodCall>[];
  const channel = MethodChannel('eve_capsuleer/queue');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() async {
    final sso = FakeSso.saved([1, 2])..pilotGrants[1] = {PilotAccess.calendar};
    esi = CalendarEsi();
    roster = CharacterRoster(sso, esi);
    await roster.load();
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'minutes': call.arguments['minutes'] ?? 0};
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    roster.dispose();
  });

  test(
    'uses the last event as a cursor, deduplicates and rejects loops',
    () async {
      esi.paging = true;
      final events = await roster.calendar(roster.active!);
      expect(events, hasLength(51));
      expect(esi.requests.last.url.queryParameters['from_event'], '50');
      esi.repeat = true;
      await expectLater(roster.calendar(roster.active!), throwsStateError);
      expect(roster.calendars[1], same(events));
    },
  );

  test(
    'sync skips declined events, keeps titles private and isolates failures',
    () async {
      final batch = await queueBatch(roster, headless: true);
      expect(batch['calendarTotal'], 1);
      final row = (batch['calendars'] as List).single;
      expect(row['id'], '1');
      expect(jsonDecode(row['schedule']), {
        '1': DateTime.utc(2031, 12, 30, 0, 5).millisecondsSinceEpoch,
        '3': DateTime.utc(2032, 1, 1, 0, 5).millisecondsSinceEpoch,
      });
      expect(esi.requests.single.url.path, '/characters/1/calendar');
      esi.status = 503;
      final retry = await queueBatch(roster);
      expect(retry['calendars'], isEmpty);
      expect(retry['queues'], hasLength(2));
      esi.status = 200;
      esi.empty = true;
      final cleared = await queueBatch(roster);
      expect((cleared['calendars'] as List).single['schedule'], '{}');
    },
  );

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      TimeScope(
        mode: TimeMode.eve,
        change: (_) {},
        child: MaterialApp(
          home: Scaffold(
            body: CalendarScreen(
              roster,
              roster.active!,
              now: () => DateTime.utc(2031, 12, 28),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'month selection, UTC year boundary, agenda and on-demand details',
    (tester) async {
      await open(tester);
      expect(find.text('December 2031'), findsOneWidget);
      expect(find.text('Fleet 1'), findsOneWidget);
      expect(find.text('Fleet 3'), findsNothing);
      await tester.tap(find.text('31'));
      await tester.pumpAndSettle();
      expect(find.text('Fleet 1'), findsNothing);
      expect(find.text('Fleet 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('January 2032'), findsOneWidget);
      expect(find.text('Fleet 3'), findsOneWidget);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('December 2031'), findsOneWidget);
      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();
      expect(find.text('Fleet 3'), findsOneWidget);
      expect(esi.requests, hasLength(1));
      await tester.tap(find.text('Fleet 1'));
      await tester.pumpAndSettle();
      expect(find.text('Organizer · Test organizer'), findsOneWidget);
      expect(find.textContaining('01:35 UTC'), findsOneWidget);
      expect(find.text('Bring frigates', findRichText: true), findsOneWidget);
      expect(esi.requests, hasLength(2));
      expect(esi.requests.every((r) => r.method == 'GET'), isTrue);
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(find.text('Pilot unavailable.'), findsOneWidget);
      expect(find.text('Fleet 1'), findsNothing);
    },
  );

  testWidgets(
    'reminders opt in for the selected pilot and permit turning off after errors',
    (tester) async {
      await open(tester);
      expect(calls.map((c) => c.method), ['calendarSettings', 'calendarSync']);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('15 minutes').last);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'calendarConfigure');
      expect(calls.last.arguments['id'], '1');
      expect(calls.last.arguments['minutes'], 15);
      expect(calls.last.arguments['schedule'], isNot(contains('Fleet')));
      esi.status = 503;
      await tester.tap(find.byTooltip('Refresh calendar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Refresh failed'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(calls.last.arguments['minutes'], 0);
    },
  );

  testWidgets('More opens Calendar, access failures prompt for authorization', (
    tester,
  ) async {
    esi.status = 403;
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Authorize with EVE'), findsOneWidget);
    esi.status = 200;
    esi.empty = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No upcoming events this month.'), findsOneWidget);
  });

  testWidgets('another pilot needs calendar access before any request', (
    tester,
  ) async {
    final one = roster.active!;
    await roster.select(2);
    await open(tester);
    expect(find.text(PilotAccess.calendar.scope), findsOneWidget);
    await expectLater(roster.calendar(one), throwsA(isA<SignInFailure>()));
    await expectLater(
      roster.calendarDetail(roster.active!, 1),
      throwsA(isA<SignInFailure>()),
    );
    expect(esi.requests, isEmpty);
  });
}
