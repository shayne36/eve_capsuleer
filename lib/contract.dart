class EveContract {
  EveContract.fromJson(Map<String, dynamic> data)
    : id = data['contract_id'] as int,
      type = data['type'] as String,
      status = data['status'] as String,
      title = (data['title'] as String? ?? '').trim(),
      availability = data['availability'] as String,
      issuer = data['issuer_id'] as int,
      issuerCorp = data['issuer_corporation_id'] as int,
      corporate = data['for_corporation'] as bool,
      assignee = data['assignee_id'] as int,
      acceptor = data['acceptor_id'] as int,
      start = data['start_location_id'] as int?,
      end = data['end_location_id'] as int?,
      issued = DateTime.parse(data['date_issued'] as String).toUtc(),
      expires = DateTime.parse(data['date_expired'] as String).toUtc(),
      accepted = _date(data['date_accepted'] as String?),
      completed = _date(data['date_completed'] as String?),
      days = data['days_to_complete'] as int?,
      price = data['price'] as num?,
      reward = data['reward'] as num?,
      collateral = data['collateral'] as num?,
      buyout = data['buyout'] as num?,
      volume = data['volume'] as num?;

  static DateTime? _date(String? value) =>
      value == null ? null : DateTime.parse(value).toUtc();

  final int id, issuer, issuerCorp, assignee, acceptor;
  final bool corporate;
  final int? start, end, days;
  final String type, status, title, availability;
  final DateTime issued, expires;
  final DateTime? accepted, completed;
  final num? price, reward, collateral, buyout, volume;

  DateTime? get deadline {
    if (status == 'outstanding') return expires;
    if (status == 'in_progress' && days != null && days! > 0) {
      return accepted?.add(Duration(days: days!));
    }
    return null;
  }

  Iterable<int> get parties => [
    issuer,
    if (corporate) issuerCorp,
    if (assignee > 0) assignee,
    if (acceptor > 0) acceptor,
  ];
}

typedef ContractItem = ({int type, int quantity, bool included, bool copy});

enum ContractFilter {
  all('All', null),
  outstanding('Outstanding', 'outstanding'),
  current('Current', 'in_progress');

  const ContractFilter(this.label, this.status);
  final String label;
  final String? status;

  bool matches(EveContract row) => status == null || row.status == status;
}

enum ContractSort {
  newest('Newest first'),
  oldest('Oldest first'),
  deadline('Deadline first'),
  reward('Highest reward'),
  price('Highest price');

  const ContractSort(this.label);
  final String label;

  int compare(EveContract a, EveContract b) {
    final order = switch (this) {
      newest => b.issued.compareTo(a.issued),
      oldest => a.issued.compareTo(b.issued),
      deadline => _byDeadline(a.deadline, b.deadline),
      reward => (b.reward ?? -1).compareTo(a.reward ?? -1),
      price => (b.price ?? -1).compareTo(a.price ?? -1),
    };
    if (order != 0) return order;
    final issued = b.issued.compareTo(a.issued);
    return issued != 0 ? issued : b.id.compareTo(a.id);
  }

  static int _byDeadline(DateTime? a, DateTime? b) {
    if (a == null) return b == null ? 0 : 1;
    return b == null ? -1 : a.compareTo(b);
  }
}
