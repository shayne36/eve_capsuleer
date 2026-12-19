enum SocialKind {
  character('Character'),
  corporation('Corporation'),
  alliance('Alliance'),
  faction('Faction'),
  npcCorp('NPC corporation'),
  agent('Agent'),
  other('Other');

  const SocialKind(this.label);
  final String label;

  static SocialKind parse(String value) => switch (value) {
    'character' => character,
    'corporation' => corporation,
    'alliance' => alliance,
    'faction' => faction,
    'npc_corp' => npcCorp,
    'agent' => agent,
    _ => other,
  };
}

// Contacts are the pilot's own ratings. Standings come from NPCs toward them.
class SocialEntry {
  const SocialEntry(
    this.id,
    this.kind,
    this.standing, {
    this.labels = const [],
    this.blocked,
    this.watched,
  });

  final int id;
  final SocialKind kind;
  final double standing;
  final bool? blocked, watched;
  final List<int> labels;

  factory SocialEntry.contact(Map<String, dynamic> row) => SocialEntry(
    row['contact_id'] as int,
    SocialKind.parse(row['contact_type'] as String),
    (row['standing'] as num).toDouble(),
    labels: (row['label_ids'] as List? ?? const []).cast<int>(),
    blocked: row['is_blocked'] as bool?,
    watched: row['is_watched'] as bool?,
  );

  factory SocialEntry.standing(Map<String, dynamic> row) => SocialEntry(
    row['from_id'] as int,
    SocialKind.parse(row['from_type'] as String),
    (row['standing'] as num).toDouble(),
  );

  String get score {
    final value = standing.toStringAsFixed(2);
    return standing > 0 ? '+$value' : value;
  }
}

enum SocialSort {
  name('Name'),
  high('Highest standing'),
  low('Lowest standing');

  const SocialSort(this.label);
  final String label;
}

class SocialReport {
  const SocialReport(
    this.rows,
    this.names, {
    this.labels = const {},
    this.labelsFailed = false,
  });
  final List<SocialEntry> rows;
  final Map<int, String> names, labels;
  final bool labelsFailed;

  String name(SocialEntry entry) =>
      names[entry.id] ?? '${entry.kind.label} #${entry.id}';
  String label(int id) => labels[id] ?? 'Label #$id';

  List<SocialEntry> filter({
    required SocialSort sort,
    String search = '',
    Object? category,
  }) {
    final query = search.trim().toLowerCase();
    final result = rows.where((row) {
      if (category is SocialKind && row.kind != category) return false;
      if (category is int && !row.labels.contains(category)) return false;
      if (category == 'blocked' && row.blocked != true) return false;
      if (category == 'watched' && row.watched != true) return false;
      return query.isEmpty ||
          name(row).toLowerCase().contains(query) ||
          row.id.toString().contains(query) ||
          row.labels.any((id) => label(id).toLowerCase().contains(query));
    }).toList();
    result.sort((a, b) {
      final order = switch (sort) {
        SocialSort.high => b.standing.compareTo(a.standing),
        SocialSort.low => a.standing.compareTo(b.standing),
        SocialSort.name => 0,
      };
      if (order != 0) return order;
      return name(a).toLowerCase().compareTo(name(b).toLowerCase());
    });
    return result;
  }
}

typedef AgentInfo = ({
  String? name,
  String? corporation,
  String? location,
  String? division,
  int? level,
  bool? locator,
});
