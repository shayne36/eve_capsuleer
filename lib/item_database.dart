import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'cache_widgets.dart';
import 'characters.dart';
import 'isk.dart';
import 'item_catalog.dart';
import 'mail_body.dart';
import 'skill_groups.dart';
import 'skill_level_boxes.dart';
import 'skills.dart';

const _accent = Color(0xff83e7f3);
const _panel = Color(0xff15253a);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

IconData itemCategoryIcon(String name) => switch (name) {
  'Ship' || 'Fighter' => Icons.rocket_launch_outlined,
  'Module' || 'Structure Module' || 'Subsystem' => Icons.settings_outlined,
  'Apparel' => Icons.checkroom,
  'Blueprint' => Icons.description_outlined,
  'Charge' => Icons.bolt,
  'Drone' => Icons.hub_outlined,
  'Implant' || 'Decryptors' => Icons.memory,
  'Material' || 'Asteroid' || 'Mining' => Icons.diamond_outlined,
  'Skill' || 'Expert Systems' => Icons.school_outlined,
  'SKINs' || 'Personalization' => Icons.palette_outlined,
  'Structure' || 'Station' || 'Starbase' => Icons.business_outlined,
  'Planetary Commodities' ||
  'Planetary Resources' ||
  'Celestial' => Icons.public,
  'Commodity' || 'Deployable' => Icons.inventory_2_outlined,
  'Uncategorized' => Icons.help_outline,
  _ => Icons.category_outlined,
};

void openDatabase(BuildContext context, CharacterRoster roster, {int? type}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ItemDatabase(roster, type: type)),
  );
}

class ItemDatabase extends StatefulWidget {
  const ItemDatabase(this.roster, {super.key, this.type});
  final CharacterRoster roster;
  final int? type;
  @override
  State<ItemDatabase> createState() => _ItemDatabaseState();
}

class _ItemDatabaseState extends State<ItemDatabase> {
  late Future<ItemCatalog> catalog = ItemCatalog.load();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: catalog,
    builder: (context, result) {
      final data = result.data;
      final type = widget.type;
      if (data != null) {
        if (type == null) return CatalogBrowser(data, widget.roster);
        final item = data.byId[type];
        if (item != null) return _Details(data, widget.roster, item);
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Database')),
        body: Center(
          child: result.hasError
              ? TextButton(
                  onPressed: () => setState(() => catalog = ItemCatalog.load()),
                  child: const Text('Retry loading database'),
                )
              : data == null
              ? const CircularProgressIndicator()
              : Text('Type #$type is missing from this catalog.'),
        ),
      );
    },
  );
}

class CatalogBrowser extends StatefulWidget {
  const CatalogBrowser(
    this.catalog,
    this.roster, {
    super.key,
    this.category,
    this.group,
    this.all = false,
  });
  final CharacterRoster roster;
  final ItemCatalog catalog;
  final String? category, group;
  final bool all;
  @override
  State<CatalogBrowser> createState() => _CatalogBrowserState();
}

class _CatalogBrowserState extends State<CatalogBrowser> {
  final input = TextEditingController();
  Timer? debounce;
  String query = '';
  List<ItemType>? matches;
  final counts = <String, int>{};
  late final List<String> labels;
  String? get category => widget.category;
  ItemCatalog get catalog => widget.catalog;

  @override
  void initState() {
    super.initState();
    if (category == null) {
      for (final e in catalog.categories.entries) {
        counts[e.key] = e.value.length;
      }
    } else {
      for (final item in catalog.categories[category]!) {
        counts[item.group] = (counts[item.group] ?? 0) + 1;
      }
    }
    labels = counts.keys.toList()..sort();
    if (category == null) {
      for (final name in ['Drone', 'Module', 'Ship']) {
        if (labels.remove(name)) labels.insert(0, name);
      }
    }
    filter('');
  }

  @override
  void dispose() {
    debounce?.cancel();
    input.dispose();
    super.dispose();
  }

  void filter(String text) {
    query = text.trim();
    matches = query.isEmpty && widget.group == null && !widget.all
        ? null
        : catalog.search(query, category: category, group: widget.group);
  }

  void search(String text) {
    debounce?.cancel();
    if (text.trim().isEmpty) {
      setState(() => filter(''));
    } else {
      debounce = Timer(const Duration(milliseconds: 160), () {
        setState(() => filter(text));
      });
    }
  }

  void open(Widget page) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.group ?? category ?? 'Database';
    final results = matches;
    final size =
        results?.length ??
        (catalog.categories[category]?.length ?? catalog.byId.length);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xff28374e),
        title: Text(title),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: TextField(
                controller: input,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                onChanged: search,
                onSubmitted: (text) {
                  debounce?.cancel();
                  setState(() => filter(text));
                },
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, color: _accent),
                  hintText: 'Search by name or type ID',
                  filled: true,
                  fillColor: _panel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: input,
                    builder: (context, value, _) => value.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              input.clear();
                              search('');
                            },
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatQuantity(size)} ${size == 1 ? "type" : "types"}${results == null ? (category == null ? " · Categories" : " · Groups") : ""}',
                      style: _muted,
                    ),
                  ),
                  Text('SDE ${catalog.build}', style: _muted),
                ],
              ),
            ),
            Expanded(
              child: results == null
                  ? ListView.builder(
                      itemCount: labels.length + (category == null ? 0 : 1),
                      itemBuilder: (context, i) {
                        final all = category != null && i == 0;
                        final name = all
                            ? 'All groups'
                            : labels[category == null ? i : i - 1];
                        return ListTile(
                          leading: Icon(
                            all
                                ? Icons.list
                                : itemCategoryIcon(category ?? name),
                            color: _accent,
                          ),
                          title: Text(name),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                formatQuantity(all ? size : counts[name]!),
                                style: _muted,
                              ),
                              const Icon(
                                Icons.chevron_right,
                                color: Colors.white54,
                              ),
                            ],
                          ),
                          onTap: () => open(
                            CatalogBrowser(
                              catalog,
                              widget.roster,
                              category: category ?? name,
                              group: category == null || all ? null : name,
                              all: all,
                            ),
                          ),
                        );
                      },
                    )
                  : results.isEmpty
                  ? const Center(child: Text('No matching items.'))
                  : ListView.builder(
                      key: ValueKey(query),
                      itemCount: results.length,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemBuilder: (context, i) {
                        final item = results[i];
                        return ListTile(
                          leading: Icon(
                            itemCategoryIcon(item.category),
                            color: _accent,
                          ),
                          title: Text(item.name),
                          subtitle: Text(
                            '${item.category} · ${item.group} · #${item.id}',
                            style: _muted,
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: Colors.white54,
                          ),
                          onTap: () =>
                              open(_Details(catalog, widget.roster, item)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// Display only base attributes. No character bonuses or fitted effects apply.
class _Details extends StatefulWidget {
  const _Details(this.catalog, this.roster, this.item);
  final ItemCatalog catalog;
  final CharacterRoster roster;
  final ItemType item;
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  ItemType get item => widget.item;
  CharacterRoster get roster => widget.roster;
  late final info = widget.catalog.details(item);

  @override
  Widget build(BuildContext context) {
    final ship = item.category == 'Ship';
    final showSkills = info.requirements.isNotEmpty;
    final showStats = info.sections.keys.any((s) => s != 'General');
    return DefaultTabController(
      length: 1 + (showStats ? 1 : 0) + (showSkills ? 1 : 0),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xff28374e),
          title: Text(item.name),
          bottom: showSkills || showStats
              ? TabBar(
                  indicatorColor: _accent,
                  labelColor: _accent,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  tabs: [
                    const Tab(text: 'Overview'),
                    if (showStats) const Tab(text: 'Attributes'),
                    if (showSkills) const Tab(text: 'Skills'),
                  ],
                )
              : null,
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: ColoredBox(
                          color: _panel,
                          child: EveImage(
                            'https://images.evetech.net/types/${item.id}/${ship ? "render?size=256" : "icon?size=64"}',
                            width: ship ? 112 : 64,
                            height: ship ? 112 : 64,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => SizedBox.square(
                              dimension: ship ? 112 : 64,
                              child: Icon(
                                itemCategoryIcon(item.category),
                                size: 36,
                                color: _accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 19,
                              ),
                            ),
                            Text(
                              '${item.category} · ${item.group}',
                              style: const TextStyle(color: _accent),
                            ),
                            Text('Type ID ${item.id}', style: _muted),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (info.sections['General'] case final data?)
                    section('General', data),
                  for (final trait in info.traits.entries) ...[
                    heading(trait.key),
                    for (final bonus in trait.value)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: MailBody('• $bonus'),
                      ),
                  ],
                  if (info.description.isNotEmpty) ...[
                    heading('Description'),
                    MailBody(info.description),
                  ],
                  const SizedBox(height: 18),
                  Text(
                    'Fenris Creations static data · ${widget.catalog.build}',
                    style: _muted,
                  ),
                ],
              ),
              if (showStats)
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    const Text(
                      'Base attributes before skills and fittings',
                      style: _muted,
                    ),
                    for (final name in {
                      'Fitting',
                      'Shield',
                      'Armor',
                      'Structure',
                      'Capacitor',
                      'Targeting',
                      'Drones',
                      'Speed and Travel',
                      ...info.sections.keys,
                    }..remove('General'))
                      if (info.sections[name] case final data?)
                        section(name, data),
                  ],
                ),
              if (showSkills)
                ListenableBuilder(
                  listenable: roster,
                  builder: (_, _) => requirements(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: _accent,
        fontWeight: FontWeight.w600,
        fontSize: 16,
      ),
    ),
  );
  Widget section(String title, Map<String, String> fields) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading(title),
      Container(
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          children: [
            for (final field in fields.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(flex: 3, child: Text(field.key)),
                    Expanded(
                      flex: 2,
                      child: Text(
                        field.value,
                        textAlign: TextAlign.end,
                        style: const TextStyle(color: _accent),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget requirements() {
    final pilot = roster.active;
    final sheet = roster.sheet;
    final known = pilot != null && sheet != null
        ? PilotSkills(sheet.skills).known
        : null;
    final missing = known == null
        ? null
        : info.requirements.entries
              .where((e) => (known[e.key]?.active ?? 0) < e.value)
              .length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Required skills', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(
          missing == null
              ? 'Load a pilot’s skills to compare levels.'
              : '${pilot!.name} · ${missing == 0 ? "All required levels active" : "$missing below the required level"}',
          style: const TextStyle(color: _accent),
        ),
        for (final e in info.requirements.entries)
          Builder(
            builder: (context) {
              final skill = known?[e.key];
              final trained = skill?.trained ?? 0;
              final active = skill?.active ?? 0;
              final label =
                  skillCatalog[e.key]?.name ??
                  widget.catalog.byId[e.key]?.name ??
                  'Skill #${e.key}';
              return Card(
                margin: const EdgeInsets.only(top: 12),
                color: _panel,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text('Required level ${e.value}'),
                      if (known != null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SkillLevelBoxes(
                              trained,
                              progress: skill == null
                                  ? 0
                                  : nextLevelProgress(skill),
                              target: e.value,
                            ),
                            Text(
                              'Active level $active',
                              style: TextStyle(
                                color: active >= e.value
                                    ? _accent
                                    : Colors.amberAccent,
                              ),
                            ),
                          ],
                        ),
                        if (trained < e.value &&
                            skillCatalog.containsKey(e.key))
                          TextButton.icon(
                            onPressed: roster.busy
                                ? null
                                : () => openPlans(context, roster, e.key),
                            icon: const Icon(Icons.playlist_add),
                            label: const Text('Add to skill plan'),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
