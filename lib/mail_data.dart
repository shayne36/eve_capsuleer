typedef MailLabel = ({int id, String name, int? unread});
typedef MailContact = ({int id, String kind});

class MailFolders {
  const MailFolders(this.labels, this.unread);
  final List<MailLabel> labels;
  final int? unread;

  factory MailFolders.fromJson(Map<String, dynamic> data) {
    final labels = <int, MailLabel>{};
    for (final row in data['labels'] as List? ?? const []) {
      final id = row['label_id'] as int?;
      if (id == null) continue;
      labels[id] = (
        id: id,
        name: row['name'] as String? ?? 'Label #$id',
        unread: row['unread_count'] as int?,
      );
    }
    return MailFolders(
      labels.values.toList(),
      data['total_unread_count'] as int?,
    );
  }
}

List<MailContact> _recipients(List? rows) => [
  for (final row in rows ?? const [])
    (id: row['recipient_id'] as int, kind: row['recipient_type'] as String),
];

class MailHeader {
  const MailHeader({
    required this.id,
    required this.subject,
    required this.sender,
    required this.sent,
    required this.unread,
    required this.labels,
    required this.recipients,
  });
  final int id;
  final String subject;
  final int? sender;
  final DateTime? sent;
  final bool unread;
  final List<int> labels;
  final List<MailContact> recipients;

  factory MailHeader.fromJson(Map<String, dynamic> row) {
    final subject = (row['subject'] as String?)?.trim();
    return MailHeader(
      id: row['mail_id'] as int,
      subject: subject == null || subject.isEmpty ? '(No subject)' : subject,
      sender: row['from'] as int?,
      sent: DateTime.tryParse(row['timestamp'] as String? ?? '')?.toUtc(),
      unread: row['is_read'] == false,
      labels: (row['labels'] as List? ?? const []).cast<int>(),
      recipients: _recipients(row['recipients'] as List?),
    );
  }

  String from(Map<int, String> names) =>
      sender == null ? 'Unknown sender' : names[sender] ?? 'Sender #$sender';
}

class MailPage {
  const MailPage(this.rows, this.next);
  final List<MailHeader> rows;
  final int? next;
  int get latest => rows.isEmpty ? 0 : rows.first.id;

  factory MailPage.fromJson(List data, {int? before}) {
    final messages = <int, MailHeader>{};
    for (final row in data) {
      final id = row['mail_id'] as int?;
      if (id == null || (before != null && id >= before)) continue;
      messages[id] = MailHeader.fromJson(row);
    }
    final rows = messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    return MailPage(
      rows,
      data.length >= 50 && rows.isNotEmpty ? rows.last.id : null,
    );
  }

  // Notification delivery needs only an ID cursor and unread incoming IDs.
  Map<String, Object> alertData(int pilot) => {
    'id': pilot.toString(),
    'latest': latest,
    'incoming': [
      for (final row in rows)
        if (row.unread && row.sender != pilot) row.id,
    ],
  };
}

class MailMessage {
  const MailMessage(this.header, this.body, this.recipients);
  final MailHeader header;
  final String body;
  final List<MailContact> recipients;

  factory MailMessage.fromJson(MailHeader header, Map<String, dynamic> row) =>
      MailMessage(
        header,
        row['body'] as String? ?? '',
        row['recipients'] == null
            ? header.recipients
            : _recipients(row['recipients'] as List),
      );
}
