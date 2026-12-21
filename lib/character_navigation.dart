import 'package:material_ui/material_ui.dart';

import 'assets.dart';
import 'calendar.dart';
import 'characters.dart';
import 'cache_widgets.dart';
import 'contracts.dart';
import 'fittings.dart';
import 'industry.dart';
import 'item_database.dart';
import 'routes.dart';
import 'mail.dart';
import 'market_orders.dart';
import 'planetary.dart';
import 'queue_tools.dart';
import 'pilot_sheet.dart';
import 'skills.dart';
import 'social.dart';
import 'training.dart';
import 'wallet.dart';

enum HomeSection { characters, corporations }

enum PilotTool {
  assets('Assets', Icons.inventory_2_outlined),
  wallet('Wallet', Icons.account_balance_wallet_outlined),
  skills('Skills', Icons.school_outlined),
  training('Training', Icons.timelapse_outlined, title: 'Training queue'),
  sheet('Pilot sheet', Icons.badge_outlined),
  plans('Plans', Icons.playlist_add_check, title: 'Skill plans'),
  alerts('Alerts', Icons.notifications_none, title: 'Queue alerts & widget'),
  market('Market', Icons.show_chart, title: 'Market Orders'),
  contracts('Contracts', Icons.description_outlined),
  industry('Industry', Icons.factory_outlined),
  planetary('Planetary', Icons.public, title: 'Planetary Industry'),
  mail('Mail', Icons.mail_outline, title: 'EVE Mail'),
  fittings('Fittings', Icons.build_outlined),
  social('Social', Icons.groups_outlined),
  calendar('Calendar', Icons.calendar_month_outlined),
  database('Database', Icons.storage_outlined),
  routes('Routes', Icons.route_outlined);

  const PilotTool(this.label, this.icon, {String? title})
    : title = title ?? label;
  final String label, title;
  final IconData icon;

  void open(BuildContext context, CharacterRoster roster, Pilot pilot) {
    if (roster.busy || roster.active?.id != pilot.id) return;
    if (this == routes) {
      openRoutes(context, roster);
      return;
    }
    if (this == database) {
      openDatabase(context, roster);
      return;
    }
    if (this == plans) {
      openPlans(context, roster);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xff28374e),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  pilot.name,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ],
            ),
            actions: [
              if (this == skills || this == training)
                IconButton(
                  tooltip: 'Skill plans',
                  icon: const Icon(Icons.playlist_add_check),
                  onPressed: () => openPlans(context, roster),
                ),
            ],
          ),
          body: SafeArea(
            child: ListenableBuilder(
              listenable: roster,
              builder: (context, _) {
                if (roster.active?.id != pilot.id) {
                  return const Center(child: Text('The active pilot changed.'));
                }
                return switch (this) {
                  assets => AssetsScreen(roster),
                  mail => MailScreen(roster, pilot, key: ValueKey(pilot.id)),
                  calendar => CalendarScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  social => SocialScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  fittings => FittingsScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  planetary => PlanetaryScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  industry => IndustryScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  contracts => ContractsScreen(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  market => MarketOrders(
                    roster,
                    pilot,
                    key: ValueKey(pilot.id),
                  ),
                  sheet => PilotSheet(roster, pilot, key: ValueKey(pilot.id)),
                  wallet => WalletScreen(roster),
                  skills => SkillsScreen(roster),
                  training => ListView(
                    children: [
                      if (roster.busy)
                        const LinearProgressIndicator()
                      else if (roster.training == null && roster.sheet == null)
                        TextButton(
                          onPressed: roster.reconnect,
                          child: const Text('Sign in'),
                        )
                      else
                        TrainingCard(
                          roster,
                          compact: true,
                          initiallyExpanded: true,
                        ),
                    ],
                  ),
                  alerts => QueueTools(roster),
                  plans ||
                  database ||
                  routes => throw StateError('Tool uses its own route'),
                };
              },
            ),
          ),
        ),
      ),
    );
  }
}

class PilotShortcuts extends StatelessWidget {
  static final _tools = PilotTool.values
      .where((tool) => tool != PilotTool.database)
      .toList(growable: false);
  const PilotShortcuts(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff182840),
    child: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth / _tools.length).clamp(
            90.0,
            130.0,
          );
          return SingleChildScrollView(
            key: const PageStorageKey('character-shortcuts'),
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final tool in _tools)
                    InkWell(
                      onTap: roster.busy
                          ? null
                          : () => tool.open(context, roster, pilot),
                      child: Container(
                        constraints: BoxConstraints(minWidth: width),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              tool.icon,
                              color: const Color(0xff83e7f3),
                              size: 23,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tool.label,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class PilotDrawer extends StatelessWidget {
  const PilotDrawer(this.roster, this.pilot, this.corporation, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  final String? corporation;
  @override
  Widget build(BuildContext context) => Drawer(
    backgroundColor: const Color(0xff121e2e),
    child: SafeArea(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 12,
            ),
            leading: ClipOval(
              child: EveImage(
                'https://images.evetech.net/characters/${pilot.id}/portrait?size=128',
                width: 50,
                height: 50,
                errorBuilder: (_, _, _) => const Icon(Icons.person),
              ),
            ),
            title: Text(
              pilot.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            subtitle: corporation == null ? null : Text(corporation!),
          ),
          const Divider(height: 1),
          for (final section in HomeSection.values)
            ListTile(
              leading: Icon(
                section == HomeSection.characters
                    ? Icons.people_outline
                    : Icons.business_outlined,
              ),
              title: Text(
                section == HomeSection.characters
                    ? 'Characters'
                    : 'Corporations',
              ),
              onTap: () {
                final navigator = Navigator.of(context);
                navigator.pop();
                navigator.pop(section);
              },
            ),
          const Divider(),
          for (final tool in PilotTool.values)
            ListTile(
              leading: Icon(tool.icon, color: const Color(0xff83e7f3)),
              title: Text(tool.title),
              onTap: roster.busy
                  ? null
                  : () {
                      Navigator.pop(context);
                      tool.open(context, roster, pilot);
                    },
            ),
        ],
      ),
    ),
  );
}
