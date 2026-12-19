import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'training.dart';

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

class FatigueSummary extends StatelessWidget {
  const FatigueSummary(this.request, {super.key});
  final Future<JumpFatigue?>? request;
  @override
  Widget build(BuildContext context) => FutureBuilder<JumpFatigue?>(
    key: ObjectKey(request),
    future: request,
    builder: (_, snap) => snap.connectionState == ConnectionState.waiting
        ? const Text('Checking jump fatigue…')
        : snap.data == null
        ? const Text('Jump fatigue unavailable')
        : _FatigueClock(snap.data!.expiry),
  );
}

class _FatigueClock extends StatefulWidget {
  const _FatigueClock(this.expiry);
  final DateTime? expiry;
  @override
  State<_FatigueClock> createState() => _FatigueClockState();
}

class _FatigueClockState extends State<_FatigueClock> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    final expiry = widget.expiry;
    if (expiry != null && expiry.isAfter(DateTime.now())) {
      timer = Timer.periodic(const Duration(seconds: 1), (tick) {
        if (!expiry.isAfter(DateTime.now())) tick.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expiry?.difference(DateTime.now());
    return left == null || left <= Duration.zero
        ? const Text('No jump fatigue', style: TextStyle(color: _cyan))
        : Text(
            'Jump fatigue · ${countdown(left)} remaining',
            style: const TextStyle(color: Color(0xffffce83)),
          );
  }
}

class PilotSheet extends StatefulWidget {
  const PilotSheet(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  @override
  State<PilotSheet> createState() => _PilotSheetState();
}

class _PilotSheetState extends State<PilotSheet> {
  late Future<PilotRequests> requests = widget.roster.pilotSheet(widget.pilot);
  bool get busy => widget.roster.busy;

  Future<void> reload({bool refresh = true}) async {
    if (busy) return;
    final next = widget.roster.pilotSheet(widget.pilot, refresh: refresh);
    setState(() {
      requests = next;
    });
    try {
      final data = await next;
      await Future.wait<Object?>([
        data.attributes,
        ?data.fatigue,
        ?data.clones,
        ?data.implants,
      ]);
    } on SignInFailure {
      // The sheet displays the sign-in error and reconnect action.
    }
  }

  Future<void> authorize(PilotAccess? preselected) async {
    final missing = PilotAccess.sheet
        .where((access) => !widget.roster.canRead(widget.pilot, access))
        .toList();
    final selected = <PilotAccess>{?preselected};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Pilot permissions'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign in as ${widget.pilot.name} for read-only access. Existing permissions are included.',
                ),
                for (final access in missing)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(access.label),
                    subtitle: Text(
                      access.scope,
                      style: const TextStyle(fontSize: 12),
                    ),
                    value: selected.contains(access),
                    onChanged: (value) => update(() {
                      if (value == true) {
                        selected.add(access);
                      } else {
                        selected.remove(access);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Authorize with EVE'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true) return;
    await widget.roster.connectPilotSheet(widget.pilot, selected);
    if (!mounted) return;
    final error = widget.roster.error;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await reload(refresh: false);
  }

  Widget section<T>(
    String title,
    IconData icon,
    Future<T?>? request,
    Widget Function(T) content, {
    PilotAccess? permission,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: const Color(0xff152338),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Icon(icon, color: _cyan, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (request == null)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Allow ${permission!.label.toLowerCase()} access for ${widget.pilot.name}.',
                    style: _muted,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.lock_open_outlined, size: 18),
                    onPressed: busy ? null : () => authorize(permission),
                    label: const Text('Choose permissions'),
                  ),
                ],
              ),
            )
          else
            FutureBuilder<T?>(
              key: ObjectKey(request),
              future: request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final value = snapshot.data;
                if (value == null) {
                  return ListTile(
                    title: Text('$title unavailable'),
                    trailing: TextButton(
                      onPressed: busy ? null : refreshNow(reload),
                      child: const Text('Retry'),
                    ),
                  );
                }
                return content(value);
              },
            ),
        ],
      ),
    );
  }

  Widget line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    child: Row(
      children: [
        Expanded(child: Text(label, style: _muted)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget list(List<Widget> children) => RefreshIndicator(
    onRefresh: refreshNow(reload),
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      children: children,
    ),
  );

  Widget attributes(PilotRequests data) => list([
    section(
      'Attributes',
      Icons.tune,
      data.attributes,
      (a) => Column(
        children: [
          for (final entry in a.values.entries)
            line(entry.key, '${entry.value}'),
          const Divider(height: 16),
          line('Bonus remaps', a.bonus?.toString() ?? 'Not reported'),
          if (a.remap != null)
            line('Last remap', TimeMode.of(context).timestamp(a.remap!)),
          if (a.cooldown != null)
            line(
              'Timed remap',
              a.cooldown!.isAfter(DateTime.now())
                  ? TimeMode.of(context).timestamp(a.cooldown!)
                  : 'Available',
            ),
          const SizedBox(height: 6),
        ],
      ),
    ),
    section(
      'Jump fatigue',
      Icons.timer_outlined,
      data.fatigue,
      (f) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: _FatigueClock(f.expiry),
          ),
          if (f.expiry?.isAfter(DateTime.now()) == true)
            line('Expires', TimeMode.of(context).timestamp(f.expiry!)),
          if (f.lastJump != null)
            line('Last jump', TimeMode.of(context).timestamp(f.lastJump!)),
          if (f.updated != null)
            line('Last update', TimeMode.of(context).timestamp(f.updated!)),
        ],
      ),
      permission: PilotAccess.fatigue,
    ),
    Text(TimeMode.of(context).label, style: _muted),
  ]);

  Widget implantList(List<String> names) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (names.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('No implants installed', style: _muted),
        ),
      for (final name in names)
        ListTile(
          dense: true,
          leading: const Icon(Icons.memory, color: _cyan),
          title: Text(name),
        ),
    ],
  );

  Widget clones(PilotRequests data) => list([
    section('Clones', Icons.people_outline, data.clones, (result) {
      final sheet = result.sheet;
      String location(EveLocation l) =>
          result.places[l.id] ?? 'Location #${l.id}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: const Text('Home station', style: _muted),
            subtitle: Text(
              sheet.home == null ? 'Not reported' : location(sheet.home!),
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
          if (sheet.lastMove != null)
            line(
              'Home changed',
              TimeMode.of(context).timestamp(sheet.lastMove!),
            ),
          if (sheet.lastJump != null)
            line(
              'Last clone jump',
              TimeMode.of(context).timestamp(sheet.lastJump!),
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              sheet.clones.isEmpty
                  ? 'No jump clones'
                  : 'Jump clones (${sheet.clones.length})',
              style: const TextStyle(fontWeight: FontWeight.w600, color: _cyan),
            ),
          ),
          for (final (index, clone) in sheet.clones.indexed)
            ExpansionTile(
              key: PageStorageKey('clone-${widget.pilot.id}-${clone.id}'),
              title: Text(
                clone.name?.trim().isNotEmpty == true
                    ? clone.name!
                    : 'Jump clone ${index + 1}',
              ),
              subtitle: Text(
                '${location(clone.location)}\n${clone.implants.length} ${clone.implants.length == 1 ? "implant" : "implants"}',
                style: _muted,
              ),
              children: [
                implantList([
                  for (final id in clone.implants)
                    result.implants[id] ?? 'Implant #$id',
                ]),
              ],
            ),
        ],
      );
    }, permission: PilotAccess.clones),
  ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        const Material(
          color: Color(0xff182840),
          child: TabBar(
            labelColor: Colors.white,
            indicatorColor: _cyan,
            tabs: [
              Tab(text: 'Attributes'),
              Tab(text: 'Clones'),
              Tab(text: 'Implants'),
            ],
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        Expanded(
          child: FutureBuilder<PilotRequests>(
            future: requests,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data;
              if (data == null) {
                return Center(
                  child: TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            await widget.roster.reconnectPilot(widget.pilot);
                            if (mounted) await reload(refresh: false);
                          },
                    child: const Text('Reconnect pilot'),
                  ),
                );
              }
              return TabBarView(
                children: [
                  attributes(data),
                  clones(data),
                  list([
                    section(
                      'Active implants',
                      Icons.memory,
                      data.implants,
                      (values) =>
                          implantList([for (final item in values) item.name]),
                      permission: PilotAccess.implants,
                    ),
                  ]),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
