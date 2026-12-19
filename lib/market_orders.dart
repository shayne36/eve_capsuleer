import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'pilot_access_prompt.dart';

const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);
const _cyan = Color(0xff83e7f3);

class MarketOrders extends StatefulWidget {
  const MarketOrders(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  @override
  State<MarketOrders> createState() => _MarketOrdersState();
}

class _MarketOrdersState extends State<MarketOrders> {
  List<MarketOrder>? rows;
  Map<int, String> items = {}, locations = {};
  bool loading = false, reconnect = false, corporation = false;
  String? error;

  bool get authorized =>
      widget.roster.canRead(widget.pilot, PilotAccess.orders);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && authorized) refresh();
    });
  }

  Future<void> authorize() async {
    await widget.roster.connectOrders(widget.pilot);
    if (mounted && authorized && widget.roster.error == null) await refresh();
  }

  Future<void> refresh() async {
    if (loading || widget.roster.busy) return;
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
    });
    try {
      final result = await widget.roster.marketOrders(widget.pilot);
      if (!mounted) return;
      setState(() {
        final hasCorporate = result.any((o) => o.corporation);
        if (!hasCorporate || rows == null) {
          corporation = hasCorporate && result.every((o) => o.corporation);
        }
        rows = result;
      });
      if (result.isNotEmpty) unawaited(resolveNames(result));
    } on SignInFailure catch (failure) {
      error = failure.message;
      reconnect = true;
      rows = null;
    } catch (_) {
      error = 'Could not load market orders.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> resolveNames(List<MarketOrder> result) async {
    final names = await widget.roster.marketItems(result);
    if (!mounted || rows != result) return;
    setState(() => items = names);
    final places = await widget.roster.marketLocations(widget.pilot, result);
    if (!mounted || rows != result) return;
    setState(() => locations = places);
  }

  @override
  Widget build(BuildContext context) {
    final roster = widget.roster;
    if (!authorized || reconnect) {
      return PilotAccessPrompt(
        roster: roster,
        icon: Icons.show_chart,
        access: const {PilotAccess.orders},
        title: 'View active orders',
        description:
            'Select ${widget.pilot.name} in EVE to see buy and sell orders, remaining quantities and expiry times.',
        error: error,
        authorize: authorize,
        retry: reconnect ? refresh : null,
      );
    }
    if (error != null) {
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
    final all = rows;
    if (all == null) return const Center(child: CircularProgressIndicator());
    final selected = all.where((o) => o.corporation == corporation);
    final buys = selected.where((o) => o.buy).toList();
    final sells = selected.where((o) => !o.buy).toList();
    return DefaultTabController(
      length: 2,
      initialIndex: buys.isEmpty && sells.isNotEmpty ? 1 : 0,
      child: Column(
        children: [
          if (all.any((o) => o.corporation))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Personal')),
                  ButtonSegment(value: true, label: Text('Corporation')),
                ],
                showSelectedIcon: false,
                selected: {corporation},
                onSelectionChanged: (value) =>
                    setState(() => corporation = value.single),
              ),
            ),
          TabBar(
            tabs: [
              Tab(text: 'Buy (${buys.length})'),
              Tab(text: 'Sell (${sells.length})'),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          Expanded(
            child: TabBarView(
              children: [orderList(buys, 'buy'), orderList(sells, 'sell')],
            ),
          ),
        ],
      ),
    );
  }

  Widget orderList(List<MarketOrder> list, String side) {
    final value = list.fold<num>(0, (sum, o) => sum + o.price * o.remaining);
    return RefreshIndicator(
      onRefresh: refreshNow(refresh),
      child: ListView.builder(
        key: PageStorageKey('$corporation-$side'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: list.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Container(
              color: const Color(0xff182840),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (corporation)
                    Text(
                      'Placed by ${widget.pilot.name} for the corporation',
                      style: _muted,
                    ),
                  if (list.isEmpty)
                    Text('No active $side orders.')
                  else ...[
                    const Text('Remaining order value', style: _muted),
                    Text(
                      formatIsk(value),
                      style: const TextStyle(
                        color: _cyan,
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Earliest expiry first · ${TimeMode.of(context).label}',
                      style: _muted,
                    ),
                  ],
                ],
              ),
            );
          }
          final order = list[index - 1];
          final location = order.region == 19000001
              ? 'Global PLEX Market'
              : locations[order.location] ?? 'Location #${order.location}';
          return _OrderTile(
            order,
            items[order.type] ?? 'Item #${order.type}',
            location,
          );
        },
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile(this.order, this.item, this.location);
  final MarketOrder order;
  final String item, location;

  String get range => switch (order.range) {
    'station' => 'Station',
    'solarsystem' => 'Solar system',
    'region' => 'Region',
    '1' => '1 jump',
    final value => '$value jumps',
  };

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: PageStorageKey(order.id),
    title: Text(item, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(location, style: _muted),
        const SizedBox(height: 4),
        Text(
          '${formatIsk(order.price)} each',
          style: const TextStyle(color: _cyan),
        ),
        Text(
          '${formatQuantity(order.remaining)} of ${formatQuantity(order.total)} remaining',
        ),
        Text(
          'Expires ${TimeMode.of(context).timestamp(order.expires)}',
          style: _muted,
        ),
      ],
    ),
    expandedAlignment: Alignment.centerLeft,
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    children: [
      Text('Remaining value · ${formatIsk(order.remaining * order.price)}'),
      if (order.buy) Text('Range · $range'),
      if (order.minimum != null)
        Text('Minimum volume · ${formatQuantity(order.minimum!)}'),
      if (order.escrow != null) Text('Escrow · ${formatIsk(order.escrow!)}'),
      Text(
        'Issued ${TimeMode.of(context).timestamp(order.issued)}',
        style: _muted,
      ),
      Text('Order #${order.id}', style: _muted),
    ],
  );
}
