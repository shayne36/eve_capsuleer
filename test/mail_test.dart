import 'dart:convert';

import 'package:eve_capsuleer/background_sync.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/mail_body.dart';
import 'package:eve_capsuleer/mail_data.dart';
import 'package:eve_capsuleer/main.dart' show MoreScreen;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

Map<String, Object> header(int id, {int from = 77, bool read = false}) => {
  'mail_id': id,
  'subject': 'Fleet briefing $id',
  'from': from,
  'is_read': read,
  'timestamp': '2026-12-18T11:30:00Z',
  'labels': [1],
  'recipients': [
    {'recipient_id': 1, 'recipient_type': 'character'},
  ],
};

class MailEsi extends FakeEsi {
  final requests = <Request>[];
  bool offline = false;
  bool denied = false;
  late final api = Esi(
    MockClient((request) async {
      requests.add(request);
      if (offline || denied) return Response('', denied ? 403 : 503);
      final url = request.url;
      final Object data = switch (url.path) {
        '/characters/1/mail/labels' => {
          'labels': [
            {'label_id': 1, 'name': 'Inbox', 'unread_count': 1},
            {'label_id': 4, 'name': 'Corporation', 'unread_count': 0},
          ],
          'total_unread_count': 2,
        },
        '/characters/1/mail' => switch (url.queryParameters['labels']) {
          '4' => [],
          '1' => [header(92)],
          _ => [header(95, from: 1), header(93, read: true), header(92)],
        },
        '/characters/1/mail/92' => {
          'body': '<b>Form up</b><br>Bring a frigate &amp; ammo.<script>hidden</script>',
          'recipients': [
            {'recipient_id': 53, 'recipient_type': 'mailing_list'},
          ],
        },
        '/characters/1/mail/lists' => [
          {'mailing_list_id': 53, 'name': 'Scout team'},
        ],
        _ => throw StateError('Unexpected mail path'),
      };
      return Response.bytes(utf8.encode(jsonEncode(data)), 200);
    }),
  );
  @override
  Future<MailFolders> mailFolders(Session session) => api.mailFolders(session);
  @override
  Future<MailPage> mailHeaders(Session session, {int? label, int? before}) =>
      api.mailHeaders(session, label: label, before: before);
  @override
  Future<MailMessage> mailMessage(Session session, MailHeader header) =>
      api.mailMessage(session, header);
  @override
  Future<Map<int, String>> mailingLists(Session session) =>
      api.mailingLists(session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MailEsi esi;
  late CharacterRoster roster;
  late FakeSso sso;
  setUp(() async {
    sso = FakeSso.saved([1, 2])..pilotGrants[1] = {PilotAccess.mail};
    esi = MailEsi();
    roster = CharacterRoster(sso, esi);
    await roster.load();
  });
  tearDown(() => roster.dispose());

  test(
    'one missing sender cannot hide other names, including cached names',
    () async {
      var requests = 0;
      final api = Esi(
        MockClient((request) async {
          requests++;
          final ids = jsonDecode(request.body) as List;
          if (ids.contains(99)) return Response('', 404);
          if (ids.contains(100)) return Response('', 503);
          return Response(
            jsonEncode([
              for (final id in ids) {'id': id, 'name': 'Pilot $id'},
            ]),
            200,
          );
        }),
      );
      await api.skillNames([1, 77]);
      expect(await api.availableNames({1, 2, 99, 3}), {
        1: 'Pilot 1',
        2: 'Pilot 2',
        3: 'Pilot 3',
      });
      final before = requests;
      expect(await api.availableNames({1, 99}), {1: 'Pilot 1'});
      expect(requests, before);
      expect(await api.availableNames({1, 100, 101}), {1: 'Pilot 1'});
      expect(requests, before + 1);
    },
  );

  test('pages use descending IDs and an exclusive cursor per folder', () async {
    final page = MailPage.fromJson([
      for (var id = 101; id <= 150; id++) header(id),
    ]);
    expect(page.latest, 150);
    expect(page.next, 101);
    final older = await roster.mailHeaders(
      roster.active!,
      label: 1,
      before: page.next,
    );
    expect(
      esi.requests.single.url.queryParameters,
      containsPair('last_mail_id', '101'),
    );
    expect(esi.requests.single.url.queryParameters['labels'], '1');
    expect(older.rows.single.id, 92);
    expect(older.next, isNull);
    final repeated = MailPage.fromJson([
      header(101),
      header(92),
      header(92),
    ], before: 101);
    expect(repeated.rows.single.id, 92);
    expect(
      MailPage.fromJson(List.filled(50, header(101)), before: 101).next,
      isNull,
    );
  });

  test('background sync sends only IDs and keeps queues available during mail outages', () async {
    final result = await queueBatch(roster, headless: true);
    expect(esi.requests.single.url.path, '/characters/1/mail');
    expect(
      esi.requests.single.url.queryParameters.containsKey('labels'),
      isFalse,
    );
    expect(result['mailTotal'], 1);
    expect(result['mail'], [
      {
        'id': '1',
        'latest': 95,
        'incoming': [92],
      },
    ]);
    expect(result['queues'], hasLength(2));
    esi.offline = true;
    final retry = await queueBatch(roster);
    expect(retry['mailTotal'], 1);
    expect(retry['mail'], isEmpty);
    expect(retry['queues'], hasLength(2));
    expect(roster.mailRevision, isEmpty);
    esi.offline = false;
    await queueBatch(roster);
    expect(roster.mailRevision, {1: 1});
  });

  test('mail is restricted to the active authorized pilot', () async {
    final one = roster.active!;
    await roster.select(2);
    await expectLater(roster.mailHeaders(one), throwsA(isA<SignInFailure>()));
    await expectLater(
      roster.mailFolders(roster.active!),
      throwsA(isA<SignInFailure>()),
    );
    await expectLater(
      esi.mailHeaders(sso.issue(2)),
      throwsA(isA<SignInFailure>()),
    );
    expect(esi.requests, isEmpty);
    sso.next = 2;
    await roster.connectMail(roster.active!);
    expect(roster.canRead(roster.active!, PilotAccess.mail), isTrue);
  });

  final calls = <MethodCall>[];
  Future<void> openMail(WidgetTester tester) async {
    const channel = MethodChannel('eve_capsuleer/queue');
    calls.clear();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'enabled': call.arguments['enabled'] ?? false};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tester.tap(find.text('EVE Mail'));
    await tester.pumpAndSettle();
  }

  testWidgets('only a tap loads the formatted message and its mailing list', (
    tester,
  ) async {
    await openMail(tester);
    expect(find.text('Inbox (1 unread)'), findsOneWidget);
    expect(esi.requests, hasLength(2));
    expect(esi.requests.last.url.queryParameters['labels'], '1');
    expect(calls.single.method, 'mailSettings');
    await tester.tap(find.text('Fleet briefing 92'));
    await tester.pumpAndSettle();
    expect(find.text('To  Scout team'), findsOneWidget);
    expect(find.text('From  Test skill 77'), findsOneWidget);
    expect(
      find.text('Form up\nBring a frigate & ammo.', findRichText: true),
      findsOneWidget,
    );
    expect(esi.requests, hasLength(4));
    expect(esi.requests.every((r) => r.method == 'GET'), isTrue);
    await roster.select(2);
    await tester.pumpAndSettle();
    expect(find.text('Mailbox unavailable.'), findsOneWidget);
    expect(find.byType(MailBody), findsNothing);
  });

  testWidgets('switches labels and opts in using the unfiltered latest ID', (
    tester,
  ) async {
    await openMail(tester);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corporation').last);
    await tester.pumpAndSettle();
    expect(find.text('No messages in this folder.'), findsOneWidget);
    expect(find.text('Fleet briefing 92'), findsNothing);
    await tester.tap(find.byTooltip('Enable new mail alerts'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'mailConfigure');
    expect(calls.last.arguments, {'id': '1', 'latest': 95, 'enabled': true});
    await tester.tap(find.byTooltip('Disable new mail alerts'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments['enabled'], isFalse);
    expect(esi.requests.where((r) => r.url.path.endsWith('/92')), isEmpty);
  });

  testWidgets('revoked access clears mail and offers reconnection', (
    tester,
  ) async {
    await openMail(tester);
    esi.denied = true;
    await tester.tap(find.byTooltip('Refresh mail'));
    await tester.pumpAndSettle();
    expect(find.text('Fleet briefing 92'), findsNothing);
    expect(find.text('Authorize with EVE'), findsOneWidget);
    expect(find.text('esi-mail.read_mail.v1'), findsOneWidget);
  });

  testWidgets(
    'web links require confirmation and unsupported schemes are inert',
    (tester) async {
      for (final link in [
        'javascript:alert(1)',
        'showinfo:1',
        'file:///tmp',
        '//example.org',
        'https://a@b.com',
        'https://bad host/',
      ]) {
        expect(mailLink(link), isNull);
      }
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: MailBody(
                '<a href="https://example.org/route">Briefing</a><img src="https://example.org/tracker">',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Briefing', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Open external link?'), findsOneWidget);
      expect(find.text('https://example.org/route'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Open external link?'), findsNothing);
    },
  );
}
