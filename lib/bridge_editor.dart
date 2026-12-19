part of 'routes.dart';

class _BridgeEditor extends StatefulWidget {
  const _BridgeEditor(this.map, this.network, this.pilot);
  final RouteMap map;
  final BridgeNetwork network;
  final String pilot;
  @override
  State<_BridgeEditor> createState() => _BridgeEditorState();
}

class _BridgeEditorState extends State<_BridgeEditor> {
  late BridgeNetwork draft = widget.network;
  String name(int id) => widget.map.systems[id]!.name;

  Future<void> add({bool paste = false}) async {
    final links = await Navigator.push<List<JumpBridge>>(
      context,
      MaterialPageRoute(builder: (_) => _AddBridges(widget.map, paste: paste)),
    );
    if (!mounted || links == null) return;
    final updated = draft.add(links);
    final added = updated.links.length - draft.links.length;
    setState(() => draft = updated);
    if (added < links.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$added new · ${links.length - added} merged with existing bridges.',
          ),
        ),
      );
    }
  }

  void edit(int index, {bool remove = false}) {
    final links = draft.links.toList();
    if (remove) {
      links.removeAt(index);
    } else {
      links[index] = links[index].toggle();
    }
    setState(() => draft = BridgeNetwork(links, enabled: draft.enabled));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Jump bridges'),
      backgroundColor: const Color(0xff28374e),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, draft),
          child: const Text('Save'),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.pilot} · ${draft.links.length} in list',
                  style: const TextStyle(
                    color: _cyan,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Add Ansiblex connections you can use. Check access and fuel in EVE. Tap Save to apply changes on this device.',
                  style: _muted,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: () => add(),
                      icon: const Icon(Icons.add),
                      label: const Text('Add bridge'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => add(paste: true),
                      icon: const Icon(Icons.content_paste),
                      label: const Text('Paste list'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(),
          if (draft.links.isEmpty)
            const Expanded(
              child: Center(child: Text('No jump bridges yet.', style: _muted)),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: draft.links.length,
                itemBuilder: (context, i) {
                  final b = draft.links[i];
                  final direction = b.both ? '↔' : '→';
                  final details = [
                    if (b.entry != null) '${name(b.from)} #${b.entry}',
                    if (b.reverseEntry != null)
                      '${name(b.to)} #${b.reverseEntry}',
                  ];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Switch(
                      value: b.enabled,
                      onChanged: (_) => edit(i),
                    ),
                    title: Text('${name(b.from)} $direction ${name(b.to)}'),
                    subtitle: Text(
                      [
                        b.both ? 'Both directions' : 'One way',
                        if (!b.enabled) 'Disabled',
                        ...details,
                      ].join(' · '),
                      style: _muted,
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove bridge',
                      onPressed: () => edit(i, remove: true),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    ),
  );
}

class _AddBridges extends StatefulWidget {
  const _AddBridges(this.map, {required this.paste});
  final RouteMap map;
  final bool paste;
  @override
  State<_AddBridges> createState() => _AddBridgesState();
}

class _AddBridgesState extends State<_AddBridges> {
  StarSystem? from, to;
  bool both = true;
  final text = TextEditingController();
  BridgeImport? preview;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> pick(bool start) async {
    final system = await showModalBottomSheet<StarSystem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          _Picker(widget.map, start ? 'Entry system' : 'Exit system'),
    );
    if (!mounted || system == null) return;
    setState(() {
      if (start) {
        from = system;
      } else {
        to = system;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = from != null && to != null && from != to;
    final result = preview;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.paste ? 'Import jump bridges' : 'Add bridge'),
        backgroundColor: const Color(0xff28374e),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: widget.paste
              ? [
                  const Text(
                    'One connection per line. Use ↔ or <-> for both directions, → or -> for one way. An optional structure ID goes before the entry system.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: text,
                    minLines: 5,
                    maxLines: 9,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Bridge list',
                      alignLabelWithHint: true,
                      hintText: 'From <-> To\nStructureID From → To',
                    ),
                    onChanged: (_) {
                      if (preview != null) setState(() => preview = null);
                    },
                  ),
                  const SizedBox(height: 12),
                  if (result == null)
                    FilledButton(
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        setState(
                          () => preview = parseBridges(text.text, widget.map),
                        );
                      },
                      child: const Text('Preview'),
                    )
                  else ...[
                    if (result.invalid.isNotEmpty)
                      Text(
                        'Unrecognized lines · ${result.invalid.take(10).join(", ")}${result.invalid.length > 10 ? " …" : ""}. Fix these lines before importing.',
                        style: const TextStyle(color: Colors.amberAccent),
                      ),
                    if (result.links.isEmpty)
                      const Text('No valid connections found.'),
                    if (result.links.isNotEmpty) ...[
                      Text(
                        'Unique connections · ${result.links.length}',
                        style: const TextStyle(color: _cyan),
                      ),
                      for (final b in result.links.take(6))
                        Text(
                          '${widget.map.systems[b.from]!.name} ${b.both ? "↔" : "→"} ${widget.map.systems[b.to]!.name}',
                        ),
                      if (result.links.length > 6)
                        Text('… and ${result.links.length - 6} more'),
                      if (result.invalid.isEmpty)
                        FilledButton(
                          onPressed: () => Navigator.pop(context, result.links),
                          child: const Text('Merge bridges'),
                        ),
                    ],
                  ],
                ]
              : [
                  Material(
                    color: _panel,
                    borderRadius: BorderRadius.circular(12),
                    child: Column(
                      children: [
                        ListTile(
                          title: Text(from?.name ?? 'Entry system'),
                          subtitle: from == null ? null : Text(from!.region),
                          leading: const Icon(Icons.trip_origin, color: _cyan),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => pick(true),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          title: Text(to?.name ?? 'Exit system'),
                          subtitle: to == null ? null : Text(to!.region),
                          leading: const Icon(
                            Icons.flag_outlined,
                            color: _cyan,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => pick(false),
                        ),
                      ],
                    ),
                  ),
                  if (from != null && from == to)
                    const Text(
                      'Choose two different systems.',
                      style: TextStyle(color: Colors.amberAccent),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Both directions'),
                    value: both,
                    onChanged: (value) => setState(() => both = value),
                  ),
                  FilledButton(
                    onPressed: !ready
                        ? null
                        : () => Navigator.pop(context, [
                            JumpBridge(from!.id, to!.id, both: both),
                          ]),
                    child: const Text('Add to list'),
                  ),
                ],
        ),
      ),
    );
  }
}
