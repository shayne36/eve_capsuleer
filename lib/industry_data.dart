class IndustryJob {
  IndustryJob.fromJson(Map<String, dynamic> row)
    : id = row['job_id'] as int,
      activity = row['activity_id'] as int,
      blueprint = row['blueprint_type_id'] as int,
      product = row['product_type_id'] as int?,
      station = row['station_id'] as int,
      runs = row['runs'] as int,
      successful = row['successful_runs'] as int?,
      licensed = row['licensed_runs'] as int?,
      probability = row['probability'] as num?,
      cost = row['cost'] as num?,
      status = row['status'] as String,
      start = DateTime.parse(row['start_date'] as String).toUtc(),
      end = DateTime.parse(row['end_date'] as String).toUtc(),
      paused = _date(row['pause_date'] as String?),
      completed = _date(row['completed_date'] as String?);

  static DateTime? _date(String? value) =>
      value == null ? null : DateTime.parse(value).toUtc();

  final int id, activity, blueprint, station, runs;
  final int? product, successful, licensed;
  final num? cost, probability;
  final String status;
  final DateTime start, end;
  final DateTime? paused, completed;

  bool get open => switch (status) {
    'active' || 'ready' || 'paused' => true,
    _ => false,
  };

  String get activityName => switch (activity) {
    1 => 'Manufacturing',
    3 => 'Time efficiency research',
    4 => 'Material efficiency research',
    5 => 'Copying',
    7 => 'Reverse engineering',
    8 => 'Invention',
    9 || 11 => 'Reactions',
    _ => 'Activity #$activity',
  };

  double? progress(DateTime now) {
    if (status == 'ready') return 1;
    final at = status == 'paused' ? paused : now;
    if (at == null || !end.isAfter(start)) return null;
    return (at.difference(start).inMilliseconds /
            end.difference(start).inMilliseconds)
        .clamp(0.0, 1.0);
  }

  static int compare(IndustryJob a, IndustryJob b) {
    if (a.open != b.open) return a.open ? -1 : 1;
    if (!a.open) return (b.completed ?? b.end).compareTo(a.completed ?? a.end);
    const priority = {'ready': 0, 'active': 1, 'paused': 2};
    final rank = priority[a.status]!.compareTo(priority[b.status]!);
    return rank == 0 ? a.end.compareTo(b.end) : rank;
  }
}

typedef MiningEntry = ({String date, int system, int type, int quantity});
