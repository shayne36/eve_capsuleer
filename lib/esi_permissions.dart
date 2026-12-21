// Shared by the sign-in flow and the public ESI release check.
const esiCompatibilityDate = '2026-12-17';
const skillsScope = 'esi-skills.read_skills.v1';
const queueScope = 'esi-skills.read_skillqueue.v1';

enum PilotAccess {
  fatigue('Jump fatigue', 'esi-characters.read_fatigue.v1'),
  clones('Home and jump clones', 'esi-clones.read_clones.v1'),
  implants('Active implants', 'esi-clones.read_implants.v1'),
  orders('Market orders', 'esi-markets.read_character_orders.v1'),
  contracts('Contracts', 'esi-contracts.read_character_contracts.v1'),
  jobs('Industry jobs', 'esi-industry.read_character_jobs.v1'),
  mining('Mining ledger', 'esi-industry.read_character_mining.v1'),
  planets('Planetary Industry', 'esi-planets.manage_planets.v1'),
  mail('EVE Mail', 'esi-mail.read_mail.v1'),
  calendar('Calendar', 'esi-calendar.read_calendar_events.v1'),
  waypoint('Set EVE waypoints', 'esi-ui.write_waypoint.v1'),
  fittings('Fittings', 'esi-fittings.read_fittings.v1'),
  contacts('Contacts and labels', 'esi-characters.read_contacts.v1'),
  standings('NPC standings', 'esi-characters.read_standings.v1');

  static const sheet = {fatigue, clones, implants};
  static const industry = {jobs, mining};
  static const social = {contacts, standings};

  const PilotAccess(this.label, this.scope);
  final String label, scope;
}

enum CorpReport {
  members(
    'Members',
    'members',
    'esi-corporations.read_corporation_membership.v1',
    'Corporation member',
  ),
  wallets(
    'Wallet balances',
    'wallets',
    'esi-wallet.read_corporation_wallets.v1',
    'Accountant or Junior Accountant',
  ),
  divisions(
    'Division names',
    'divisions',
    'esi-corporations.read_divisions.v1',
    'Director',
  );

  const CorpReport(this.title, this.path, this.scope, this.role);
  final String title, path, scope, role;
}

const walletScope = 'esi-wallet.read_character_wallet.v1';
const assetsScope = 'esi-assets.read_assets.v1';
const structuresScope = 'esi-universe.read_structures.v1';
const locationScope = 'esi-location.read_location.v1';
const shipScope = 'esi-location.read_ship_type.v1';
const homeScopes = [walletScope, locationScope, shipScope];

List<String> loginScopes({
  required bool homeDetails,
  required bool wallet,
  required bool assets,
  required bool structures,
  required Set<PilotAccess> pilotAccess,
  required Set<CorpReport> reports,
}) => [
  skillsScope,
  queueScope,
  if (homeDetails) ...homeScopes,
  if (wallet && !homeDetails) walletScope,
  if (assets) assetsScope,
  if (structures) structuresScope,
  for (final access in PilotAccess.values)
    if (pilotAccess.contains(access)) access.scope,
  for (final report in reports) report.scope,
];
