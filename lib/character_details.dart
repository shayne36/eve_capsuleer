import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'character_navigation.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'pilot_sheet.dart';
import 'skill_level_boxes.dart';
import 'training.dart';

const _accent = Color(0xff83e7f3);
const _secondary = TextStyle(color: Color(0xffd1d9e7), fontSize: 13);

class CharacterDetails extends StatelessWidget {
  const CharacterDetails(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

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
              Image.asset(
                'assets/character-ship.png',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                excludeFromSemantics: true,
              ),
              SafeArea(
                child: FutureBuilder<HomeDetails>(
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
                                  child: Image.network(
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
                                      if (details.data?.location
                                          case final location?)
                                        Text(
                                          location,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      if (details.data?.ship case final ship?)
                                        Text(ship),
                                      if (details.data?.docked
                                          case final docked?)
                                        Text(
                                          docked ? 'Docked' : 'In space',
                                          style: _secondary,
                                        ),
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
                                  if (!roster.hasHome(pilot))
                                    TextButton.icon(
                                      icon: const Icon(
                                        Icons.add_location_alt_outlined,
                                      ),
                                      label: Text(
                                        roster.hasWallet(pilot)
                                            ? 'Location & ship'
                                            : 'Wallet, location & ship',
                                      ),
                                      onPressed: roster.busy
                                          ? null
                                          : () => roster.connectHome(pilot),
                                    ),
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

class _Strip extends StatelessWidget {
  const _Strip({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Material(color: const Color(0xd9232e41), child: child),
  );
}
