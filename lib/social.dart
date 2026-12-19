import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'pilot_access_prompt.dart';
import 'social_data.dart';

const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);
const _cyan = Color(0xff83e7f3);

enum _Tab {
  contacts('Contacts', PilotAccess.contacts),
  standings('Standings', PilotAccess.standings),
  agents('Agents', PilotAccess.standings);

  const _Tab(this.label, this.access);
  final String label;
  final PilotAccess access;
}

class _Feed {
  SocialReport? report;
  String? error;
  bool loading = false;
  bool denied = false;
}

class SocialScreen extends StatefulWidget {
  const SocialScreen(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  CharacterRoster get roster => widget.roster;
  Pilot get pilot => widget.pilot;
  final feeds = {for (final access in PilotAccess.social) access: _Feed()};
  final agents = <int, Future<AgentInfo>>{};

  bool authorized(PilotAccess access) => roster.canRead(pilot, access);

  Future<void> refresh(PilotAccess access) async {
    final feed = feeds[access]!;
    if (!mounted || feed.loading || !authorized(access)) return;
    setState(() {
      feed.loading = true;
      feed.denied = false;
      feed.error = null;
    });
    try {
      feed.report = await roster.social(pilot, access);
      if (access == PilotAccess.standings) agents.clear();
    } on SignInFailure catch (failure) {
      feed.report = null;
      feed.denied = true;
      feed.error = failure.message;
    } catch (_) {
      feed.error = feed.report == null
          ? access == PilotAccess.contacts
                ? 'Could not load contacts.'
                : 'Could not load NPC standings.'
          : 'Refresh failed. Showing previous records.';
    } finally {
      if (mounted) setState(() => feed.loading = false);
    }
  }

  Widget prompt([PilotAccess? access]) => PilotAccessPrompt(
    roster: roster,
    access: PilotAccess.social,
    icon: Icons.groups_outlined,
    title: 'View contacts and standings',
    description:
        'Select ${pilot.name} in EVE to see personal contacts, labels, NPC standings and agents. Existing permissions are included.',
    error: feeds[access]?.error,
    retry: access != null && authorized(access) ? () => refresh(access) : null,
    authorize: () async {
      await roster.connectSocial(pilot);
      if (!mounted || roster.error != null) return;
      for (final entry in feeds.entries) {
        if (entry.value.denied) await refresh(entry.key);
      }
    },
  );

  Widget page(_Tab tab) {
    final feed = feeds[tab.access]!;
    if (!authorized(tab.access) || feed.denied) return prompt(tab.access);
    return _SocialList(
      key: ValueKey(tab),
      tab: tab,
      feed: feed,
      busy: roster.busy,
      refresh: () => refresh(tab.access),
      agent: (id) => agents.putIfAbsent(id, () => roster.esi.agentInfo(id)),
      forgetAgent: agents.remove,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!PilotAccess.social.any(authorized)) return prompt();
    return DefaultTabController(
      length: _Tab.values.length,
      child: Column(
        children: [
          TabBar(tabs: [for (final tab in _Tab.values) Tab(text: tab.label)]),
          Expanded(
            child: TabBarView(
              children: [for (final tab in _Tab.values) page(tab)],
            ),
          ),
        ],
      ),
    );
  }
}

typedef _AgentLookup = Future<AgentInfo> Function(int id);

class _SocialList extends StatefulWidget {
  const _SocialList({
    super.key,
    required this.tab,
    required this.feed,
    required this.busy,
    required this.refresh,
    required this.agent,
    required this.forgetAgent,
  });
  final _Tab tab;
  final _Feed feed;
  final bool busy;
  final Future<void> Function() refresh;
  final _AgentLookup agent;
  final ValueChanged<int> forgetAgent;

  @override
  State<_SocialList> createState() => _SocialListState();
}

class _SocialListState extends State<_SocialList>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final search = TextEditingController();
  final scroll = ScrollController();
  late SocialSort sort = widget.tab == _Tab.contacts
      ? SocialSort.name
      : SocialSort.high;
  Object category = 'all';

  @override
  void initState() {
    super.initState();
    loadFirstPage();
  }

  @override
  void didUpdateWidget(_SocialList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy && !widget.busy) loadFirstPage();
  }

  void loadFirstPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.busy) return;
      final feed = widget.feed;
      if (!feed.loading && feed.report == null && feed.error == null) {
        widget.refresh();
      }
    });
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void change(VoidCallback update) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(update);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final feed = widget.feed;
    final data = feed.report;
    final busy = widget.busy || feed.loading;
    final contacts = widget.tab == _Tab.contacts;
    final agents = widget.tab == _Tab.agents;
    if (data == null && feed.error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final filters = <Object, String>{
      'all': contacts ? 'All contacts' : 'All standings',
      for (final kind in SocialKind.values)
        if (data?.rows.any((row) => row.kind == kind) == true) kind: kind.label,
      if (contacts) ...{
        'blocked': 'Blocked',
        'watched': 'Watched',
        if (data != null)
          for (final id in data.rows.expand((row) => row.labels).toSet())
            id: 'Label · ${data.label(id)}',
      },
    };
    final selected = agents
        ? SocialKind.agent
        : filters.containsKey(category)
        ? category
        : 'all';
    final rows =
        data?.filter(sort: sort, search: search.text, category: selected) ??
        const <SocialEntry>[];
    final empty = switch (widget.tab) {
      _Tab.contacts => 'No personal contacts.',
      _Tab.standings => 'No NPC standings.',
      _Tab.agents => 'No agents in this pilot’s standings.',
    };
    return Column(
      children: [
        if (feed.loading) const LinearProgressIndicator(minHeight: 2),
        if (feed.error != null)
          ListTile(
            title: Text(feed.error!),
            trailing: TextButton(
              onPressed: busy ? null : refreshNow(widget.refresh),
              child: const Text('Retry'),
            ),
          ),
        if (data != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: search,
                    decoration: InputDecoration(
                      hintText: contacts
                          ? 'Search contacts or labels'
                          : 'Search ${widget.tab.label.toLowerCase()}',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.clear),
                              onPressed: () => change(search.clear),
                            ),
                    ),
                    onChanged: (_) => change(() {}),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh ${widget.tab.label.toLowerCase()}',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : refreshNow(widget.refresh),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: agents
                      ? const Text('Agents with standings', style: _muted)
                      : DropdownButton<Object>(
                          value: selected,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (final entry in filters.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  entry.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) change(() => category = value);
                          },
                        ),
                ),
                const SizedBox(width: 12),
                Text('${rows.length}', style: _muted),
                PopupMenuButton<SocialSort>(
                  tooltip: 'Sort by ${sort.label.toLowerCase()}',
                  icon: const Icon(Icons.sort),
                  initialValue: sort,
                  onSelected: (order) => change(() => sort = order),
                  itemBuilder: (_) => [
                    for (final order in SocialSort.values)
                      PopupMenuItem(value: order, child: Text(order.label)),
                  ],
                ),
              ],
            ),
          ),
          if (data.labelsFailed)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Label names unavailable. Refresh to try again.',
                style: _muted,
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: busy ? () async {} : refreshNow(widget.refresh),
              child: ListView.builder(
                controller: scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: rows.isEmpty ? 1 : rows.length,
                itemBuilder: (context, index) {
                  if (rows.isEmpty) {
                    final filtered =
                        search.text.trim().isNotEmpty ||
                        (!agents && selected != 'all');
                    return Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        filtered ? 'No matching records.' : empty,
                        textAlign: TextAlign.center,
                      ),
                    );
                  }
                  final row = rows[index];
                  final title = data.name(row);
                  if (agents) {
                    return _AgentRow(
                      key: ObjectKey(row),
                      row: row,
                      title: title,
                      load: widget.agent,
                      forget: widget.forgetAgent,
                    );
                  }
                  final subtitle = [
                    row.kind.label,
                    if (row.blocked == true) 'Blocked',
                    if (row.watched == true) 'Watched',
                    for (final id in row.labels) data.label(id),
                  ];
                  return ListTile(
                    leading: Icon(_icon(row.kind), color: _cyan),
                    title: Text(title),
                    subtitle: Text(subtitle.join(' · '), style: _muted),
                    trailing: _score(row),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

IconData _icon(SocialKind kind) => switch (kind) {
  SocialKind.character => Icons.person_outline,
  SocialKind.corporation || SocialKind.npcCorp => Icons.business,
  SocialKind.alliance => Icons.groups_outlined,
  SocialKind.faction => Icons.flag_outlined,
  SocialKind.agent => Icons.badge_outlined,
  SocialKind.other => Icons.help_outline,
};

Widget _score(SocialEntry row) => Text(
  row.score,
  style: TextStyle(
    fontWeight: FontWeight.bold,
    fontSize: 16,
    color: row.standing > 0
        ? const Color(0xff77e2bc)
        : row.standing < 0
        ? const Color(0xffff918c)
        : const Color(0xffb4c5d9),
  ),
);

class _AgentRow extends StatefulWidget {
  const _AgentRow({
    super.key,
    required this.row,
    required this.title,
    required this.load,
    required this.forget,
  });
  final SocialEntry row;
  final String title;
  final _AgentLookup load;
  final ValueChanged<int> forget;
  @override
  State<_AgentRow> createState() => _AgentRowState();
}

class _AgentRowState extends State<_AgentRow> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(Icons.badge_outlined, color: _cyan),
    title: Text(widget.title),
    subtitle: _score(widget.row),
    onExpansionChanged: (value) => setState(() => expanded = value),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (expanded)
        FutureBuilder<AgentInfo>(
          future: widget.load(widget.row.id),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Agent details unavailable.', style: _muted),
                trailing: TextButton(
                  onPressed: () {
                    setState(() {
                      widget.forget(widget.row.id);
                    });
                  },
                  child: const Text('Retry'),
                ),
              );
            }
            final agent = snapshot.data;
            if (agent == null) return const LinearProgressIndicator();
            final details = [
              if (agent.level != null) 'Level ${agent.level}',
              ?agent.division,
              if (agent.locator == true) 'Locator agent',
            ];
            return SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (agent.name != null && agent.name != widget.title)
                    Text(agent.name!),
                  if (details.isNotEmpty)
                    Text(
                      details.join(' · '),
                      style: const TextStyle(color: _cyan),
                    ),
                  Text(agent.corporation ?? 'Corporation unavailable'),
                  Text(agent.location ?? 'Location unavailable', style: _muted),
                ],
              ),
            );
          },
        ),
    ],
  );
}
