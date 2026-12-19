import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'isk.dart';

class CorporationProfile extends StatelessWidget {
  const CorporationProfile(this.corp, this.saved, {super.key});
  final Corporation? corp;
  final int saved;

  @override
  Widget build(BuildContext context) {
    final profile = corp;
    final count = '$saved saved ${saved == 1 ? 'pilot' : 'pilots'}';
    if (profile == null) return Text(count);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '[${profile.ticker}] · ${profile.members} members · $count',
            style: const TextStyle(color: Colors.cyanAccent),
          ),
          const SizedBox(height: 6),
          if (profile.ceo != null) Text('CEO  ${profile.ceo}'),
          if (profile.alliance != null) Text('Alliance  ${profile.alliance}'),
          if (profile.founded != null) Text('Founded  ${profile.founded}'),
          if (profile.iskTax != null || profile.lpTax != null)
            Text(
              [
                if (profile.iskTax != null) 'ISK tax ${profile.iskTax}%',
                if (profile.lpTax != null) 'LP tax ${profile.lpTax}%',
              ].join(' · '),
            ),
          if (profile.npc) const Text('NPC corporation'),
        ],
      ),
    );
  }
}

class CorporationReports extends StatefulWidget {
  const CorporationReports(this.roster, this.corp, this.pilots, {super.key});
  final CharacterRoster roster;
  final Corporation corp;
  final List<Pilot> pilots;

  @override
  State<CorporationReports> createState() => _CorporationReportsState();
}

class _CorporationReportsState extends State<CorporationReports> {
  late Pilot pilot = widget.pilots.first;
  CorpReport report = CorpReport.members;
  final search = TextEditingController();
  List<ReportRow>? rows;
  String? error;
  bool busy = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void select(Pilot next, CorpReport type) {
    setState(() {
      pilot = next;
      report = type;
      rows = null;
      error = null;
      search.clear();
    });
  }

  Future<void> load({bool authorize = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      rows = null;
      error = null;
      search.clear();
    });
    try {
      final roster = widget.roster;
      if (authorize) {
        await roster.authorizeReport(pilot, report);
        if (!mounted) return;
        if (roster.error != null) throw SignInFailure(roster.error!);
      }
      rows = await roster.readReport(pilot, widget.corp.id, report);
    } on SignInFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not load the report. Please retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final granted = widget.roster.authorizedFor(pilot, report);
    final query = search.text.trim().toLowerCase();
    final matches =
        rows?.where((r) => r.label.toLowerCase().contains(query)).toList() ??
        [];
    final total = rows?.fold<num>(0, (sum, row) => sum + (row.balance ?? 0));
    return Scaffold(
      appBar: AppBar(title: const Text('Corporation reports')),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: matches.length + 1,
          itemBuilder: (context, index) {
            if (index > 0) {
              final row = matches[index - 1];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row.label),
                subtitle: row.balance != null
                    ? Text(formatIsk(row.balance!))
                    : row.value != null
                    ? Text(row.value!)
                    : null,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.corp.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                const Text('Access as'),
                DropdownButton<Pilot>(
                  value: pilot,
                  isExpanded: true,
                  items: [
                    for (final p in widget.pilots)
                      DropdownMenuItem(value: p, child: Text(p.name)),
                  ],
                  onChanged: busy ? null : (p) => select(p!, report),
                ),
                const SizedBox(height: 10),
                const Text('Report'),
                DropdownButton<CorpReport>(
                  value: report,
                  isExpanded: true,
                  items: [
                    for (final r in CorpReport.values)
                      DropdownMenuItem(value: r, child: Text(r.title)),
                  ],
                  onChanged: busy ? null : (r) => select(pilot, r!),
                ),
                Text('Required access · ${report.role}'),
                const SizedBox(height: 12),
                if (!granted) ...[
                  Text(
                    'Sign in as ${pilot.name} to request read-only access. EVE checks this pilot’s corporation roles. Existing permissions are included.',
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    report.scope,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: Icon(granted ? Icons.refresh : Icons.lock_open),
                  label: Text(
                    !granted
                        ? 'Authorize with EVE'
                        : rows == null
                        ? 'Load report'
                        : 'Refresh report',
                  ),
                  onPressed: busy ? null : () => load(authorize: !granted),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null) ...[
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  if (granted)
                    TextButton(
                      onPressed: busy ? null : () => load(authorize: true),
                      child: const Text('Sign in again'),
                    ),
                ],
                if (rows != null) ...[
                  const Divider(height: 28),
                  if (rows!.isEmpty)
                    Text(
                      report == CorpReport.divisions
                          ? 'No custom division names.'
                          : 'No entries returned.',
                    )
                  else if (report == CorpReport.members) ...[
                    TextField(
                      controller: search,
                      decoration: const InputDecoration(
                        labelText: 'Search members',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    Text('${matches.length} of ${rows!.length} members'),
                  ] else if (report == CorpReport.wallets)
                    Text(
                      'Total  ${formatIsk(total!)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
