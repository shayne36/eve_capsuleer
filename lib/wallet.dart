import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'isk.dart';

class WalletScreen extends StatelessWidget {
  const WalletScreen(this.roster, {super.key});
  final CharacterRoster roster;

  @override
  Widget build(BuildContext context) {
    final pilot = roster.active;
    if (pilot != null && roster.hasWallet(pilot)) {
      return _History(roster, pilot, key: ValueKey(pilot.id));
    }
    if (roster.busy) return const Center(child: CircularProgressIndicator());
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              size: 44,
              color: Color(0xff80deea),
            ),
            const SizedBox(height: 16),
            Text(
              pilot?.name ?? 'Personal wallet',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            Text(
              pilot == null
                  ? 'Add a pilot to view their wallet.'
                  : 'Sign in as ${pilot.name} to grant read-only access to your balance, journal and market transactions.',
              textAlign: TextAlign.center,
            ),
            if (roster.error != null)
              Text(
                roster.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: !roster.ready
                  ? roster.load
                  : pilot == null
                  ? roster.add
                  : () => roster.connectWallet(pilot),
              icon: const Icon(Icons.lock_open_outlined),
              label: Text(
                !roster.ready
                    ? 'Retry'
                    : pilot == null
                    ? 'Add pilot'
                    : 'Authorize with EVE',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _History extends StatefulWidget {
  const _History(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  WalletFeed feed = WalletFeed.journal;
  final entries = <int, WalletEntry>{};
  int? next;
  num? balance;
  bool loading = true;
  bool balanceLoading = true;
  String? error;
  bool reconnect = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load({bool older = false, bool refreshBalance = true}) async {
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
      if (refreshBalance) balanceLoading = true;
    });
    try {
      final session = await widget.roster.walletSession(widget.pilot);
      if (!mounted) return;
      await Future.wait([
        if (refreshBalance) fetchBalance(session),
        fetchPage(session, older),
      ]);
    } on SignInFailure catch (e) {
      error = e.message;
      reconnect = true;
    } catch (_) {
      error = 'Could not load wallet. Please retry.';
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
          balanceLoading = false;
        });
      }
    }
  }

  Future<void> fetchBalance(Session session) async {
    try {
      balance = await widget.roster.esi.walletBalance(session);
    } on SignInFailure catch (e) {
      balance = null;
      error = e.message;
      reconnect = true;
    } catch (_) {
      balance = null;
    }
    if (mounted) setState(() => balanceLoading = false);
  }

  Future<void> fetchPage(Session session, bool older) async {
    final page = await widget.roster.esi.walletPage(
      session,
      feed,
      cursor: older ? next : null,
    );
    if (!mounted) return;
    if (!older) entries.clear();
    for (final row in page.entries) {
      entries[row.id] = row;
    }
    next = page.next;
  }

  @override
  Widget build(BuildContext context) {
    final rows = entries.values.toList();
    final disabled = loading || widget.roster.busy;
    return RefreshIndicator(
      onRefresh: () async {
        if (!disabled) await load();
      },
      child: ListView.builder(
        key: ValueKey(feed),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: rows.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Container(
              color: const Color(0xff142338),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.pilot.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh wallet',
                        onPressed: disabled ? null : () => load(),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  Text(
                    balanceLoading
                        ? 'Loading balance…'
                        : balance == null
                        ? 'Balance unavailable'
                        : formatIsk(balance!),
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(color: const Color(0xff98dfc3)),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<WalletFeed>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: WalletFeed.journal,
                        label: Text('Journal'),
                      ),
                      ButtonSegment(
                        value: WalletFeed.transactions,
                        label: Text('Transactions'),
                      ),
                    ],
                    selected: {feed},
                    onSelectionChanged: disabled
                        ? null
                        : (choice) {
                            if (feed == choice.single) return;
                            feed = choice.single;
                            entries.clear();
                            next = null;
                            load(refreshBalance: false);
                          },
                  ),
                ],
              ),
            );
          }
          if (i > rows.length) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  if (loading)
                    const CircularProgressIndicator()
                  else if (error != null) ...[
                    Text(
                      widget.roster.error ?? error!,
                      textAlign: TextAlign.center,
                    ),
                    if (reconnect)
                      TextButton(
                        onPressed: disabled
                            ? null
                            : () async {
                                await widget.roster.connectWallet(widget.pilot);
                                if (mounted && widget.roster.error == null) {
                                  await load();
                                }
                              },
                        child: const Text('Reconnect'),
                      ),
                    TextButton(
                      onPressed: disabled ? null : () => load(),
                      child: const Text('Retry'),
                    ),
                  ] else if (rows.isEmpty)
                    Text(
                      feed == WalletFeed.journal
                          ? 'No journal entries'
                          : 'No market transactions',
                    )
                  else if (next != null)
                    OutlinedButton(
                      onPressed: disabled
                          ? null
                          : () => load(older: true, refreshBalance: false),
                      child: const Text('Load older entries'),
                    )
                  else
                    const Text('End of available history'),
                ],
              ),
            );
          }
          final row = rows[i - 1];
          final amount = row.amount;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xff203044))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row.date.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      row.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (amount != null)
                      Text(
                        '${amount > 0 ? "+" : ""}${formatIsk(amount)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: amount < 0
                              ? const Color(0xffffaba5)
                              : const Color(0xff98dfc3),
                        ),
                      ),
                  ],
                ),
                if (row.detail.isNotEmpty)
                  Text(
                    row.detail,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
