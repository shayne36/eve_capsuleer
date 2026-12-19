import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'cache_widgets.dart';
import 'eve_sso.dart';
import 'fitting_data.dart';
import 'pilot_access_prompt.dart';

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);
const _channel = MethodChannel('eve_capsuleer/fittings');

class FittingsScreen extends StatefulWidget {
  const FittingsScreen(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  @override
  State<FittingsScreen> createState() => _FittingsScreenState();
}

class _FittingsScreenState extends State<FittingsScreen> {
  CharacterRoster get roster => widget.roster;
  Pilot get pilot => widget.pilot;
  bool get authorized => roster.canRead(pilot, PilotAccess.fittings);
  bool get active => mounted && roster.active?.id == pilot.id;
  FitStore get store => FitStore(pilot.id);

  List<ShipFit>? fits;
  Map<int, String> names = {};
  List<ImportedFit>? local;
  String? error, localError;
  bool loading = false, saving = false, reconnect = false;
  String query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!active) return;
      updateLocal();
      if (authorized) refresh();
    });
  }

  Future<void> refresh() async {
    if (loading || roster.busy || !active || !authorized) return;
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
    });
    try {
      final data = await roster.fittings(pilot);
      if (!active) return;
      fits = data.fits;
      names = data.names;
    } on SignInFailure catch (failure) {
      fits = null;
      query = '';
      names = {};
      reconnect = true;
      error = failure.message;
    } catch (_) {
      error = fits == null
          ? 'Could not load fittings.'
          : 'Refresh failed. Showing previous fittings.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> updateLocal([List<ImportedFit>? replacement]) async {
    if (!active || saving) return;
    setState(() {
      saving = true;
      localError = null;
    });
    try {
      if (replacement != null) await store.save(replacement);
      local = replacement ?? await store.load();
    } catch (_) {
      localError = replacement == null
          ? 'Could not load local fittings.'
          : 'Could not save changes on this device.';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> importFit() async {
    final imported = await Navigator.push<ImportedFit>(
      context,
      MaterialPageRoute(builder: (_) => _ImportFit(pilot, roster)),
    );
    if (!mounted || !active || imported == null) return;
    if (local!.any((fit) => fit.text == imported.text)) {
      _notice(context, 'This fitting is already on this device.');
      return;
    }
    await updateLocal([imported, ...local!]);
  }

  Future<void> remove(ImportedFit fit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove local fitting?'),
        content: Text(
          'Remove “${fit.name}” from this device? Your EVE fittings will stay unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (active && confirmed == true) {
      await updateLocal([...local!]..remove(fit));
    }
  }

  void open({ShipFit? fit, ImportedFit? imported}) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => ListenableBuilder(
          listenable: roster,
          builder: (context, _) {
            if (!active || (fit != null && !authorized)) {
              return Scaffold(
                appBar: AppBar(),
                body: const Center(child: Text('Fitting unavailable.')),
              );
            }
            return _Detail(pilot, names, fit, imported);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        const TabBar(
          tabs: [
            Tab(text: 'EVE'),
            Tab(text: 'On device'),
          ],
        ),
        Expanded(child: TabBarView(children: [online(), device()])),
      ],
    ),
  );

  Widget online() {
    if (!authorized || reconnect) {
      return PilotAccessPrompt(
        roster: roster,
        access: const {PilotAccess.fittings},
        icon: Icons.build_outlined,
        title: 'Read saved fittings',
        description:
            'Choose ${pilot.name} in EVE to view saved ship fittings. Existing permissions are included. You can also import fittings in On device without granting access.',
        authorize: () async {
          await roster.connectFittings(pilot);
          if (active && authorized && roster.error == null) await refresh();
        },
        error: error,
        retry: authorized ? refresh : null,
      );
    }
    final visible =
        fits
            ?.where(
              (fit) =>
                  query.isEmpty ||
                  fit.title.toLowerCase().contains(query) ||
                  fit.types.any(
                    (id) => (names[id] ?? id.toString()).toLowerCase().contains(
                      query,
                    ),
                  ),
            )
            .toList() ??
        [];
    final busy = loading || roster.busy;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search fits, ships or items',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (text) =>
                      setState(() => query = text.trim().toLowerCase()),
                ),
              ),
              IconButton(
                tooltip: 'Refresh fittings',
                onPressed: busy ? null : refreshNow(refresh),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (loading) const LinearProgressIndicator(minHeight: 2),
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: busy ? null : refreshNow(refresh),
              child: const Text('Retry'),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: refreshNow(refresh),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: visible.isEmpty ? 1 : visible.length,
              itemBuilder: (context, index) {
                if (visible.isEmpty) {
                  if (fits == null) return const SizedBox.shrink();
                  return _empty(
                    fits!.isEmpty
                        ? 'No saved fittings for ${pilot.name}.'
                        : 'No matching fittings.',
                  );
                }
                final fit = visible[index];
                return ListTile(
                  leading: _ship(fit.hull, 52),
                  title: Text(
                    fit.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    names[fit.hull] ?? 'Ship #${fit.hull}',
                    style: _muted,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(fit: fit),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget device() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          icon: const Icon(Icons.content_paste),
          label: const Text('Import from clipboard'),
          onPressed: saving || local == null ? null : importFit,
        ),
      ),
      if (saving) const LinearProgressIndicator(minHeight: 2),
      if (localError != null)
        ListTile(
          title: Text(localError!),
          trailing: TextButton(
            onPressed: saving ? null : updateLocal,
            child: const Text('Reload'),
          ),
        ),
      Expanded(
        child: ListView.builder(
          itemCount: local?.isEmpty == true ? 1 : local?.length ?? 0,
          itemBuilder: (context, index) {
            if (local!.isEmpty) {
              return _empty(
                'Imported fittings for ${pilot.name} will appear here. They stay on this device.',
              );
            }
            final fit = local![index];
            return ListTile(
              leading: const Icon(Icons.build_outlined),
              title: Text(fit.name),
              subtitle: Text(fit.hull, style: _muted),
              onTap: () => open(imported: fit),
              trailing: IconButton(
                tooltip: 'Remove local fitting',
                icon: const Icon(Icons.delete_outline),
                onPressed: saving ? null : () => remove(fit),
              ),
            );
          },
        ),
      ),
    ],
  );
}

Widget _empty(String text) => Padding(
  padding: const EdgeInsets.all(32),
  child: Text(text, textAlign: TextAlign.center, style: _muted),
);

Widget _ship(int hull, double size) => EveImage(
  'https://images.evetech.net/types/$hull/render?size=${size > 60 ? 256 : 128}',
  width: size,
  height: size,
  fit: BoxFit.cover,
  errorBuilder: (_, _, _) => SizedBox(
    width: size,
    height: size,
    child: const Icon(Icons.rocket_launch_outlined, color: _cyan),
  ),
);

void _notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class _Detail extends StatelessWidget {
  const _Detail(this.pilot, this.names, this.fit, this.imported);
  final Pilot pilot;
  final ShipFit? fit;
  final ImportedFit? imported;
  final Map<int, String> names;

  Future<void> export(BuildContext context, String text, bool share) async {
    try {
      if (share) {
        await _channel.invokeMethod<void>('share', text);
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) _notice(context, 'EFT fitting copied.');
      }
    } catch (_) {
      if (context.mounted) {
        _notice(
          context,
          share ? 'Could not open sharing.' : 'Could not copy fitting.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ship = fit;
    final eft = imported?.text ?? ship?.eft(names);
    final hull = ship == null
        ? imported!.hull
        : names[ship.hull] ?? 'Ship #${ship.hull}';
    return Scaffold(
      appBar: AppBar(
        title: Text(pilot.name),
        backgroundColor: const Color(0xff28374e),
        actions: [
          IconButton(
            tooltip: 'Copy EFT fitting',
            icon: const Icon(Icons.copy),
            onPressed: eft == null ? null : () => export(context, eft, false),
          ),
          IconButton(
            tooltip: 'Share fitting',
            icon: const Icon(Icons.share),
            onPressed: eft == null ? null : () => export(context, eft, true),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                if (ship != null) ...[
                  _ship(ship.hull, 88),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        imported?.name ?? ship!.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        hull,
                        style: const TextStyle(color: _cyan, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (eft == null)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Export unavailable. Some items or names could not be resolved.',
                  style: _muted,
                ),
              ),
            if (ship == null) ...[
              const Divider(height: 28),
              SelectableText(imported!.text),
            ] else ...[
              if (ship.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(ship.description, style: _muted),
                ),
              if (ship.groups.isEmpty) _empty('No items fitted.'),
              for (final group in FitGroup.values)
                if (ship.groups[group] case final items?) ...[
                  const Divider(height: 22),
                  Text(
                    group.label,
                    style: const TextStyle(
                      color: _cyan,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          if (!group.stacked && group != FitGroup.other)
                            SizedBox(
                              width: 32,
                              child: Text(
                                '${int.parse(item.flag.substring(group.flag.length)) + 1}',
                                style: _muted,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              names[item.type] ?? 'Item #${item.type}',
                            ),
                          ),
                          if (group.stacked || item.quantity != 1)
                            Text(' ×${item.quantity}'),
                        ],
                      ),
                    ),
                ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ImportFit extends StatefulWidget {
  const _ImportFit(this.pilot, this.roster);
  final Pilot pilot;
  final CharacterRoster roster;
  @override
  State<_ImportFit> createState() => _ImportFitState();
}

class _ImportFitState extends State<_ImportFit> {
  final input = TextEditingController();
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      final text = data?.text;
      if (text == null || text.trim().isEmpty) {
        setState(() => error = 'No text found on the clipboard.');
        return;
      }
      input.text = text;
      setState(() => error = null);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not read the clipboard.');
    }
  }

  void save() {
    try {
      final fit = ImportedFit.parse(input.text);
      Navigator.pop(context, fit);
    } on FormatException catch (failure) {
      setState(() => error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import fitting')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.roster,
        builder: (context, _) {
          if (widget.roster.active?.id != widget.pilot.id) {
            return _empty('The active pilot changed.');
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Review one EFT fitting for ${widget.pilot.name}. Saving keeps the text on this device. Module compatibility is not checked.',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: paste,
                  icon: const Icon(Icons.content_paste),
                  label: const Text('Paste EFT'),
                ),
              ),
              TextField(
                controller: input,
                autocorrect: false,
                enableSuggestions: false,
                minLines: 6,
                maxLines: 14,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: '[Ship type, Fitting name]\nModule name',
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: save,
                child: const Text('Save on device'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
