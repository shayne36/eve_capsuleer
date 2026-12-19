import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'contract.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'pilot_access_prompt.dart';

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

String _label(String value) => value.isEmpty
    ? 'Unknown'
    : value[0].toUpperCase() + value.substring(1).replaceAll('_', ' ');

class ContractsScreen extends StatefulWidget {
  const ContractsScreen(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  @override
  State<ContractsScreen> createState() => _ContractsScreenState();
}

class _ContractsScreenState extends State<ContractsScreen> {
  List<EveContract>? rows;
  Map<int, String> parties = {}, locations = {};
  ContractSort sort = ContractSort.newest;
  bool loading = false, reconnect = false;
  String? error;
  bool get authorized =>
      widget.roster.canRead(widget.pilot, PilotAccess.contracts);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && authorized) refresh();
    });
  }

  Future<void> authorize() async {
    await widget.roster.connectContracts(widget.pilot);
    if (mounted && authorized) await refresh();
  }

  Future<void> refresh() async {
    if (loading || widget.roster.busy) return;
    setState(() {
      loading = true;
      reconnect = false;
      error = null;
    });
    try {
      final result = await widget.roster.contracts(widget.pilot);
      if (!mounted) return;
      rows = result;
      if (result.isNotEmpty) unawaited(resolveNames(result));
    } on SignInFailure catch (failure) {
      error = failure.message;
      reconnect = true;
      rows = null;
    } catch (_) {
      error = 'Could not load contracts.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> resolveNames(List<EveContract> result) async {
    final names = await widget.roster.contractParties(result);
    if (!mounted || rows != result) return;
    setState(() => parties = names);
    final places = await widget.roster.locationLabels(widget.pilot, {
      for (final row in result) ...[?row.start, ?row.end],
    });
    if (!mounted || rows != result) return;
    setState(() => locations = places);
  }

  @override
  Widget build(BuildContext context) {
    if (!authorized || reconnect) {
      return PilotAccessPrompt(
        roster: widget.roster,
        access: const {PilotAccess.contracts},
        icon: Icons.description_outlined,
        title: 'View character contracts',
        description:
            'Select ${widget.pilot.name} in EVE to see contracts issued by, assigned to or accepted by this pilot.',
        error: error,
        authorize: authorize,
        retry: reconnect ? refresh : null,
      );
    }
    final all = rows;
    if (error != null && all == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            TextButton(
              onPressed: refreshNow(refresh),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (all == null) return const Center(child: CircularProgressIndicator());
    final sorted = all.toList()..sort(sort.compare);
    return DefaultTabController(
      length: ContractFilter.values.length,
      child: Column(
        children: [
          TabBar(
            labelPadding: EdgeInsets.zero,
            labelStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            tabs: [
              for (final filter in ContractFilter.values)
                Tab(text: filter.label),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            ListTile(
              title: const Text('Refresh failed. Showing previous contracts.'),
              trailing: TextButton(
                onPressed: refreshNow(refresh),
                child: const Text('Retry'),
              ),
            ),
          Expanded(
            child: TabBarView(
              children: [
                for (final filter in ContractFilter.values)
                  contractList(filter, sorted.where(filter.matches).toList()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget contractList(ContractFilter filter, List<EveContract> list) {
    final summary = switch (filter) {
      ContractFilter.all => 'Last 30 days plus contracts in progress',
      ContractFilter.outstanding => 'Awaiting acceptance',
      ContractFilter.current => 'In progress',
    };
    return Column(
      children: [
        Container(
          color: const Color(0xff182840),
          padding: const EdgeInsets.only(left: 16, right: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${list.length} ${list.length == 1 ? 'contract' : 'contracts'}',
                ),
              ),
              PopupMenuButton<ContractSort>(
                tooltip: 'Sort contracts',
                initialValue: sort,
                onSelected: (value) => setState(() => sort = value),
                itemBuilder: (_) => [
                  for (final option in ContractSort.values)
                    PopupMenuItem(value: option, child: Text(option.label)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort, size: 19, color: _cyan),
                      const SizedBox(width: 6),
                      Text(sort.label, style: const TextStyle(color: _cyan)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: refreshNow(refresh),
            child: ListView.builder(
              key: PageStorageKey(filter),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: list.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(summary, style: _muted),
                        if (list.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 24),
                            child: Text('No contracts in this view.'),
                          ),
                      ],
                    ),
                  );
                }
                final row = list[index - 1];
                return _ContractTile(
                  row,
                  widget.roster,
                  widget.pilot,
                  parties,
                  locations,
                  key: ValueKey(row.id),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _ContractTile extends StatelessWidget {
  const _ContractTile(
    this.row,
    this.roster,
    this.pilot,
    this.parties,
    this.locations, {
    super.key,
  });
  final EveContract row;
  final CharacterRoster roster;
  final Pilot pilot;
  final Map<int, String> parties, locations;

  String party(int id) => id == pilot.id ? pilot.name : parties[id] ?? '#$id';
  String location(int id) => locations[id] ?? 'Location #$id';

  @override
  Widget build(BuildContext context) {
    final status = _label(row.status);
    final type = _label(row.type);
    final deadline = row.deadline;
    final issuer = row.corporate ? party(row.issuerCorp) : party(row.issuer);
    final money = [
      if (row.price != null && (row.price != 0 || row.type != 'courier'))
        'Price · ${formatIsk(row.price!)}',
      if (row.reward != null && (row.reward != 0 || row.type == 'courier'))
        'Reward · ${formatIsk(row.reward!)}',
    ];
    return ExpansionTile(
      key: PageStorageKey(row.id),
      title: Text(
        row.title.isEmpty ? type : row.title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [if (row.title.isNotEmpty) type, status].join(' · '),
            style: TextStyle(
              color: deadline == null ? const Color(0xffb4c5d9) : _cyan,
            ),
          ),
          Text('From $issuer', style: _muted),
          for (final line in money) Text(line),
          if (row.type == 'courier' && row.start != null && row.end != null)
            Text(
              '${location(row.start!)} → ${location(row.end!)}',
              style: _muted,
            ),
          if (deadline != null)
            Text(
              '${row.status == 'outstanding' ? 'Expires' : 'Due'} ${TimeMode.of(context).timestamp(deadline)}',
              style: _muted,
            )
          else if (row.completed != null)
            Text(
              'Completed ${TimeMode.of(context).timestamp(row.completed!)}',
              style: _muted,
            )
          else
            Text(
              'Issued ${TimeMode.of(context).timestamp(row.issued)}',
              style: _muted,
            ),
        ],
      ),
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        Text('Availability · ${_label(row.availability)}'),
        if (row.corporate) Text('Issued by ${party(row.issuer)} for $issuer'),
        if (row.assignee > 0) Text('Assigned to ${party(row.assignee)}'),
        if (row.acceptor > 0) Text('Accepted by ${party(row.acceptor)}'),
        if (row.start != null && (row.type != 'courier' || row.end == null))
          Text(location(row.start!)),
        if (row.collateral != null && row.type == 'courier')
          Text('Collateral · ${formatIsk(row.collateral!)}'),
        if (row.buyout != null && row.type == 'auction')
          Text('Buyout · ${formatIsk(row.buyout!)}'),
        if (row.volume != null) Text('Volume · ${row.volume} m³'),
        if (row.days != null && row.days! > 0)
          Text('Days to complete · ${row.days}'),
        if (deadline != null || row.completed != null)
          Text(
            'Issued ${TimeMode.of(context).timestamp(row.issued)}',
            style: _muted,
          ),
        if (row.accepted != null)
          Text(
            'Accepted ${TimeMode.of(context).timestamp(row.accepted!)}',
            style: _muted,
          ),
        Text(
          'Contract #${row.id} · ${TimeMode.of(context).label}',
          style: _muted,
        ),
        if (row.type == 'item_exchange' || row.type == 'auction')
          TextButton.icon(
            icon: const Icon(Icons.inventory_2_outlined),
            label: const Text('View items'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              builder: (_) => _Items(roster, pilot, row.id),
            ),
          ),
      ],
    );
  }
}

class _Items extends StatefulWidget {
  const _Items(this.roster, this.pilot, this.id);
  final CharacterRoster roster;
  final Pilot pilot;
  final int id;
  @override
  State<_Items> createState() => _ItemsState();
}

class _ItemsState extends State<_Items> {
  late var request = widget.roster.contractItems(widget.pilot, widget.id);
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        const ListTile(title: Text('Contract items'), trailing: CloseButton()),
        Expanded(
          child: FutureBuilder(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(
                      () => request = widget.roster.contractItems(
                        widget.pilot,
                        widget.id,
                      ),
                    ),
                    child: const Text('Items unavailable. Retry'),
                  ),
                );
              }
              final rows = snapshot.data;
              if (rows == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (rows.isEmpty) {
                return const Center(child: Text('No items listed.'));
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final entry = rows[index];
                  final item = entry.item;
                  return ListTile(
                    title: Text('${entry.name}${item.copy ? ' (copy)' : ''}'),
                    subtitle: Text(
                      item.included
                          ? 'Offered by issuer'
                          : 'Requested by issuer',
                    ),
                    trailing: Text('× ${formatQuantity(item.quantity)}'),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
