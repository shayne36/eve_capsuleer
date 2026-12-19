import 'dart:convert';

class CalendarEvent {
  CalendarEvent.fromJson(Map<String, dynamic> data)
    : id = data['event_id'] as int,
      start = DateTime.parse((data['event_date'] ?? data['date']) as String)
          .toUtc(),
      title = data['title'] as String? ?? 'Untitled event',
      response =
          (data['event_response'] ?? data['response']) as String? ??
          'not_responded',
      important = (data['importance'] as int? ?? 0) > 0;

  final int id;
  final DateTime start;
  final String title, response;
  final bool important;

  String get status => switch (response) {
    'not_responded' => 'No response',
    'accepted' => 'Accepted',
    'tentative' => 'Tentative',
    'declined' => 'Declined',
    _ => response.replaceAll('_', ' '),
  };
}

class CalendarDetail extends CalendarEvent {
  CalendarDetail.fromJson(super.data)
    : owner = data['owner_name'] as String,
      duration = Duration(minutes: data['duration'] as int),
      description = data['text'] as String,
      super.fromJson();

  final String owner, description;
  final Duration duration;
}

// Notification storage receives only event identifiers and UTC timestamps.
String calendarSchedule(List<CalendarEvent> events) => jsonEncode({
  for (final event in events)
    if (event.response != 'declined')
      event.id.toString(): event.start.millisecondsSinceEpoch,
});
