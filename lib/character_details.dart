import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'cache_widgets.dart';
import 'character_navigation.dart';
import 'corporation_reports.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'pilot_sheet.dart';
import 'skill_level_boxes.dart';
import 'training.dart';

const _accent = Color(0xff83e7f3);
const _secondary = TextStyle(color: Color(0xffd1d9e7), fontSize: 13);

enum _Backdrop {
  illustration('Ship illustration', Icons.image_outlined),
  hull('Current ship', Icons.rocket_launch_outlined),
  plain('Plain background', Icons.color_lens_outlined);

  const _Backdrop(this.label, this.icon);
  final String label;
  final IconData icon;
}

class CharacterDetails extends StatefulWidget {
  const CharacterDetails(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  @override
  State<CharacterDetails> createState() => _CharacterDetailsState();
}

class _CharacterDetailsState extends State<CharacterDetails> {
  static const _storage = FlutterSecureStorage();
  CharacterRoster get roster => widget.roster;
  Pilot get pilot => widget.pilot;
  String get _key => 'eve.backdrop.v1.${pilot.id}';
  _Backdrop _backdrop = _Backdrop.illustration;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void didUpdateWidget(CharacterDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pilot.id != pilot.id) _restore();
  }

  Future<void> _restore() async {
    final key = _key;
    _saving = true;
    _backdrop = _Backdrop.illustration;
    try {
      final saved = await _storage.read(key: key);
      if (!mounted || key != _key) return;
      _backdrop =
          _Backdrop.values.where((item) => item.name == saved).firstOrNull ??
          _Backdrop.illustration;
    } catch (_) {
      // The built-in illustration also works if storage is unavailable.
    } finally {
      if (mounted && key == _key) setState(() => _saving = false);
    }
  }

  Future<void> _chooseBackground() async {
    final key = _key;
    final choice = await showModalBottomSheet<_Backdrop>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  'Character background',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                subtitle: Text(pilot.name),
              ),
              for (final option in _Backdrop.values)
                ListTile(
                  selected: option == _backdrop,
                  selectedColor: _accent,
                  leading: Icon(option.icon),
                  title: Text(option.label),
                  subtitle: option == _Backdrop.hull
                      ? Text(
                          roster.hasHome(pilot)
                              ? 'Shows the current hull. Uses the illustration if unavailable.'
                              : 'Enable location and ship access to see your hull.',
                        )
                      : null,
                  trailing: option == _backdrop
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, option),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (!mounted || key != _key || choice == null || choice == _backdrop) {
      return;
    }
    setState(() => _saving = true);
    try {
      await _storage.write(key: key, value: choice.name);
      if (mounted && key == _key) _backdrop = choice;
    } catch (_) {
      if (mounted && key == _key) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the background. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted && key == _key) setState(() => _saving = false);
    }
  }

  Widget _background(Future<HomeDetails>? details) {
    if (_backdrop == _Backdrop.plain) return const SizedBox.shrink();
    final illustration = Image.asset(
      'assets/character-ship.png',
      fit: BoxFit.cover,
      alignment: Alignment.bottomCenter,
      excludeFromSemantics: true,
    );
    if (_backdrop == _Backdrop.illustration) return illustration;
    return FutureBuilder<HomeDetails>(
      key: ValueKey(pilot.id),
      future: details,
      builder: (context, snapshot) {
        final type = snapshot.data?.ship?.type;
        if (type == null || details == null) return illustration;
        return EveImage(
          'https://images.evetech.net/types/$type/render?size=1024',
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => illustration,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: roster,
    builder: (context, _) => FutureBuilder<Corporation?>(
      future: roster.corporations[pilot.id],
      builder: (context, snapshot) {
        final corp = snapshot.data;
        final profile = roster.esi.profileFor(pilot.id);
        final summary = roster.summaries[pilot.id];
        return Scaffold(
          drawer: PilotDrawer(roster, pilot, corp?.name),
          bottomNavigationBar: PilotShortcuts(roster, pilot),
          appBar: AppBar(
            leading: const BackButton(),
            backgroundColor: const Color(0xff28374e),
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pilot.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                Text(
                  corp == null
                      ? snapshot.connectionState == ConnectionState.waiting
                            ? 'Loading corporation…'
                            : 'Corporation unavailable'
                      : '${corp.name} [${corp.ticker}]',
                  style: _secondary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Character background',
                onPressed: _saving ? null : _chooseBackground,
                icon: const Icon(Icons.wallpaper_outlined),
              ),
              IconButton(
                tooltip: 'Refresh character',
                onPressed: roster.busy ? null : roster.refreshHome,
                icon: const Icon(Icons.sync),
              ),
              Builder(
                builder: (context) => IconButton(
                  tooltip: 'Character menu',
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
            ],
          ),
          body: Stack(
            fit: StackFit.expand,
            children: [
              _background(summary?.details),
              SafeArea(
                child: FutureBuilder<HomeDetails>(
                  key: ValueKey(pilot.id),
                  future: summary?.details,
                  builder: (context, details) => RefreshIndicator(
                    onRefresh: () async {
                      if (!roster.busy) await roster.refreshHome();
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        if (roster.busy)
                          const LinearProgressIndicator(minHeight: 2),
                        if (roster.error != null)
                          _Strip(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(roster.error!),
                            ),
                          ),
                        _Strip(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                ClipOval(
                                  child: EveImage(
                                    'https://images.evetech.net/characters/${pilot.id}/portrait?size=256',
                                    width: 64,
                                    height: 64,
                                    fit: BoxFit.cover,
                                    excludeFromSemantics: true,
                                    errorBuilder: (_, _, _) =>
                                        const SizedBox.square(
                                          dimension: 64,
                                          child: Icon(Icons.person, size: 42),
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (summary != null)
                                        _FlightDetails(roster, pilot, details),
                                      if (corp?.alliance case final name?)
                                        Text(
                                          name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (profile?.birthday
                                          case final birthday?)
                                        Text(
                                          'Born $birthday',
                                          style: _secondary,
                                        ),
                                      if (roster.lastUpdated[pilot.id]
                                          case final updated?)
                                        Text(
                                          'Last updated ${TimeMode.of(context).schedule(updated)}',
                                          style: _secondary,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _Strip(
                          child: FutureBuilder<SkillSheet?>(
                            future: summary?.sheet,
                            builder: (context, snap) {
                              final sheet = snap.data;
                              return ExpansionTile(
                                tilePadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 4,
                                ),
                                title: Text(
                                  sheet == null
                                      ? snap.connectionState ==
                                                ConnectionState.waiting
                                            ? 'Loading skills…'
                                            : 'Skills unavailable'
                                      : formatSkillPoints(sheet.total),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: _accent,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (details.data?.balance
                                        case final balance?)
                                      Text(
                                        formatIsk(balance),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    if (profile?.security case final status?)
                                      Text(
                                        'Security status  ${status.toStringAsFixed(2)}',
                                      ),
                                  ],
                                ),
                                expandedCrossAxisAlignment:
                                    CrossAxisAlignment.start,
                                expandedAlignment: Alignment.centerLeft,
                                childrenPadding: const EdgeInsets.fromLTRB(
                                  14,
                                  0,
                                  14,
                                  12,
                                ),
                                children: [
                                  if (sheet != null) ...[
                                    Text(
                                      '${sheet.skills.where((s) => s.trained > 0).length} trained skills · ${sheet.skills.where((s) => s.trained == 5).length} at level V',
                                    ),
                                    Text(
                                      '${formatSkillPoints(sheet.unallocated)} unallocated',
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                        _Strip(
                          child: ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.badge_outlined,
                              color: _accent,
                            ),
                            title: const Text('Attributes, clones & implants'),
                            subtitle: roster.canRead(pilot, PilotAccess.fatigue)
                                ? FatigueSummary(roster.jumpFatigue[pilot.id])
                                : null,
                            trailing: const Icon(Icons.arrow_forward, size: 20),
                            onTap: roster.busy
                                ? null
                                : () => PilotTool.sheet.open(
                                    context,
                                    roster,
                                    pilot,
                                  ),
                          ),
                        ),
                        if (roster.active?.id == pilot.id)
                          _Strip(child: TrainingCard(roster, compact: true)),
                        if (corp != null && !corp.npc)
                          _Strip(
                            child: ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.business_outlined,
                                color: _accent,
                              ),
                              title: const Text('Corporation reports'),
                              subtitle: Text(corp.name, style: _secondary),
                              trailing: const Icon(
                                Icons.arrow_forward,
                                size: 20,
                              ),
                              onTap: roster.busy
                                  ? null
                                  : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => CorporationReports(
                                          roster,
                                          corp,
                                          [pilot],
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        if (!roster.busy && summary == null)
                          _Strip(
                            child: TextButton(
                              onPressed: () => roster.reconnectPilot(pilot),
                              child: const Text('Sign in'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _FlightDetails extends StatelessWidget {
  const _FlightDetails(this.roster, this.pilot, this.details);
  final CharacterRoster roster;
  final Pilot pilot;
  final AsyncSnapshot<HomeDetails> details;

  @override
  Widget build(BuildContext context) {
    if (!roster.hasHome(pilot)) {
      if (roster.busy) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            roster.hasWallet(pilot)
                ? 'Location and ship access needed'
                : 'Wallet, location and ship access needed',
            style: _secondary,
          ),
          FilledButton.tonalIcon(
            onPressed: () => roster.connectHome(pilot),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: const Text('Authorize with EVE'),
          ),
        ],
      );
    }
    final location = details.data?.location;
    final ship = details.data?.ship;
    final loading = details.connectionState == ConnectionState.waiting;
    if (loading && !details.hasData) {
      return const Text('Loading location and ship…', style: _secondary);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (location != null) ...[
          Text(
            location.system,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          if (location.dock case final dock?) Text(dock, style: _secondary),
        ] else
          const Text('Location unavailable', style: _secondary),
        Text(ship?.label ?? 'Ship unavailable'),
        if (location != null)
          Text(location.docked ? 'Docked' : 'In space', style: _secondary),
        if (!loading && (location == null || ship == null))
          TextButton.icon(
            onPressed: roster.busy ? null : roster.reload,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Retry location and ship'),
          ),
      ],
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Material(color: const Color(0xd9232e41), child: child),
  );
}
