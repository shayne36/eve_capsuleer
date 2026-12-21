import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'isk.dart';
import 'local_date.dart';
import 'server_status.dart';
import 'training.dart' show countdown;

const _cyan = Color(0xff83e7f3);
const _muted = Color(0xffb4c5d9);
const _panel = Color(0xff15253a);

Color _color(ServiceState state) => switch (state) {
  ServiceState.online => const Color(0xff62e6b3),
  ServiceState.partial || ServiceState.outage => const Color(0xffff8791),
  ServiceState.checking || ServiceState.unknown => _muted,
  _ => const Color(0xffffbf69),
};

void openServerStatus(BuildContext context, ServerStatus server) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xff28374e),
          title: const Text('Server status'),
          actions: [
            ListenableBuilder(
              listenable: server,
              builder: (_, _) => IconButton(
                tooltip: 'Refresh server status',
                onPressed: server.loading ? null : server.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ),
          ],
        ),
        body: SafeArea(child: ServerPanel(server)),
      ),
    ),
  );
}

class ServerPanel extends StatefulWidget {
  const ServerPanel(this.server, {super.key, this.compact = false});
  final ServerStatus server;
  final bool compact;
  @override
  State<ServerPanel> createState() => _ServerPanelState();
}

class _ServerPanelState extends State<ServerPanel> with WidgetsBindingObserver {
  ServerStatus get server => widget.server;
  Timer? poll, tick;
  bool current = false;
  bool foreground =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    current = ModalRoute.isCurrentOf(context) ?? true;
    watch();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    watch();
    if (foreground && current) setState(() {});
  }

  void watch() {
    if (!current || !foreground) {
      poll?.cancel();
      tick?.cancel();
      poll = tick = null;
      return;
    }
    if (poll != null) return;
    if (!widget.compact) {
      tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
    // Returning from details or another tab shares the current check.
    final last = server.lastAttempt;
    const interval = Duration(minutes: 1);
    final elapsed = last == null ? interval : server.clock().difference(last);
    final delay = elapsed.isNegative || elapsed >= interval
        ? Duration.zero
        : interval - elapsed;
    poll = Timer(delay, () {
      server.refresh();
      poll = Timer.periodic(interval, (_) => server.refresh());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    poll?.cancel();
    tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: server,
    builder: (_, _) => widget.compact ? summary() : details(),
  );

  Widget status(ServiceState state) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 9, color: _color(state)),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          state.label,
          style: TextStyle(color: _color(state), fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );

  Widget summary() {
    final count = server.population?.players;
    return Material(
      color: const Color(0xff101e2f),
      child: InkWell(
        onTap: () => openServerStatus(context, server),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Tranquility',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      status(server.state),
                    ],
                  ),
                ),
                if (count != null)
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${formatQuantity(count)} ${count == 1 ? "player" : "players"}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: _cyan,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 20, color: _muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> officialStatus() async {
    try {
      if (await launchUrl(
        Uri.https('status.eveonline.com', '/'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // A browser may not be installed on the device.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open status.eveonline.com.')),
      );
    }
  }

  Widget details() {
    final mode = TimeMode.of(context);
    final now = server.clock();
    final count = server.lastCount;
    final stale = count != null && server.population == null;
    final report = server.services;
    final elapsed = count == null
        ? null
        : (stale ? server.countedAt! : now).difference(count.started);
    return RefreshIndicator(
      onRefresh: server.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (server.loading) const LinearProgressIndicator(),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 14,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Tranquility',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    status(server.state),
                  ],
                ),
                const SizedBox(height: 16),
                if (count != null) ...[
                  Text(
                    formatQuantity(count.players),
                    style: TextStyle(
                      fontSize: 36,
                      color: stale ? _muted : _cyan,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    stale ? 'Last known player count' : 'Players online',
                    style: const TextStyle(color: _muted),
                  ),
                ] else
                  Text(
                    server.loading
                        ? 'Checking player count…'
                        : 'Player count unavailable',
                  ),
                if (server.countedAt case final checked?) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Checked ${mode.timestamp(checked)}',
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
          if (!server.loading && (server.population == null || report == null))
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                server.population == null && report == null
                    ? 'Live status unavailable. Pull down to retry.'
                    : report == null
                    ? 'Service reports are unavailable.'
                    : 'Could not refresh the live player count.',
                style: const TextStyle(color: Colors.amberAccent),
              ),
            ),
          heading('Server details'),
          card([
            row(
              'EVE time',
              Text('${TimeMode.eve.clock(now, seconds: true)} UTC'),
            ),
            if (count != null) ...[
              if (elapsed != null && !elapsed.isNegative)
                row(
                  stale ? 'Uptime at last check' : 'Uptime',
                  Text(countdown(elapsed)),
                ),
              row(
                'Started',
                Text(mode.timestamp(count.started), textAlign: TextAlign.end),
              ),
              row('Server build', Text(count.version)),
            ],
          ]),
          heading('Fenris Creations service reports'),
          card([
            row('Game server', status(report?.game ?? ServiceState.unknown)),
            row('Login', status(report?.login ?? ServiceState.unknown)),
            row('ESI', status(report?.esi ?? ServiceState.unknown)),
          ]),
          if (report != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Checked ${mode.timestamp(server.reportedAt!)}',
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: officialStatus,
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('EVE Online status page'),
          ),
        ],
      ),
    );
  }

  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        color: _cyan,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
  Widget card(List<Widget> rows) => Container(
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
    child: Column(children: rows),
  );
  Widget row(String name, Widget value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(name, style: const TextStyle(color: _muted)),
        ),
        const SizedBox(width: 8),
        Flexible(flex: 2, child: value),
      ],
    ),
  );
}
