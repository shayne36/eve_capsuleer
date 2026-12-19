import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'mail_body.dart';
import 'mail_data.dart';
import 'pilot_access_prompt.dart';

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);
const _channel = MethodChannel('eve_capsuleer/queue');

class MailScreen extends StatelessWidget {
  const MailScreen(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  Widget prompt({
    String? error,
    VoidCallback? retry,
    VoidCallback? authorize,
  }) => PilotAccessPrompt(
    roster: roster,
    access: const {PilotAccess.mail},
    icon: Icons.mail_outline,
    title: 'Read EVE Mail',
    description:
        'Select ${pilot.name} in EVE. Background sync checks headers. Messages load when opened and stay unread in EVE until you mark them there. Existing permissions are included.',
    error: error,
    retry: retry,
    authorize: authorize ?? () => roster.connectMail(pilot),
  );

  @override
  Widget build(BuildContext context) => roster.canRead(pilot, PilotAccess.mail)
      ? _Mailbox(this, roster.mailRevision[pilot.id] ?? 0)
      : prompt();
}

class _Mailbox extends StatefulWidget {
  const _Mailbox(this.screen, this.revision);
  final MailScreen screen;
  final int revision;
  @override
  State<_Mailbox> createState() => _MailboxState();
}

class _MailboxState extends State<_Mailbox> {
  CharacterRoster get roster => widget.screen.roster;
  Pilot get pilot => widget.screen.pilot;
  bool get active =>
      mounted &&
      roster.active?.id == pilot.id &&
      roster.canRead(pilot, PilotAccess.mail);
  MailFolders? folders;
  final rows = <MailHeader>[];
  final names = <int, String>{};
  int? label, next;
  bool initial = true,
      loading = false,
      retryOlder = false,
      denied = false,
      enabled = false,
      saving = false;
  String? error, alertError;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!active) return;
      alerts();
      refresh();
    });
  }

  @override
  void didUpdateWidget(_Mailbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active &&
            !loading &&
            !saving &&
            (!scroll.hasClients || scroll.offset <= 0)) {
          refresh();
        }
      });
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> alerts([bool? change]) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      // Start from the newest unfiltered ID, even when viewing an older label.
      final latest = change == true
          ? (await withCacheMode(
              CacheMode.sync,
              () => roster.mailHeaders(pilot),
            )).latest
          : 0;
      if (!active) return;
      final result = await _channel.invokeMapMethod<String, dynamic>(
        change == null ? 'mailSettings' : 'mailConfigure',
        {
          'id': pilot.id.toString(),
          if (change != null) ...{'enabled': change, 'latest': latest},
        },
      );
      if (!active) return;
      enabled = result?['enabled'] as bool? ?? enabled;
      alertError = result?['message'] as String?;
    } on MissingPluginException {
      alertError = 'Mail notifications require Android.';
    } catch (_) {
      alertError = 'Could not update mail notifications. Please retry.';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> refresh({bool older = false, bool changed = false}) async {
    if (loading || roster.busy || !active) return;
    setState(() {
      loading = true;
      retryOlder = older;
      error = null;
      denied = false;
    });
    try {
      if (!older && !changed) {
        try {
          final fresh = await roster.mailFolders(pilot);
          if (!active) return;
          folders = fresh;
          if (initial) {
            label = fresh.labels
                .where((l) => l.name.toLowerCase() == 'inbox')
                .firstOrNull
                ?.id;
          } else if (label != null && !fresh.labels.any((l) => l.id == label)) {
            label = null;
            rows.clear();
            next = null;
          }
        } on SignInFailure {
          rethrow;
        } catch (_) {
          error = 'Could not refresh mail labels.';
        }
      }
      final page = await roster.mailHeaders(
        pilot,
        label: label,
        before: older ? next : null,
      );
      final senders = await roster.mailNames(page.rows);
      if (!active) return;
      if (!older) {
        rows.clear();
        names.clear();
      }
      final seen = rows.map((h) => h.id).toSet();
      rows.addAll(page.rows.where((h) => seen.add(h.id)));
      names.addAll(senders);
      next = page.next;
      initial = false;
    } on SignInFailure catch (failure) {
      rows.clear();
      names.clear();
      next = null;
      denied = true;
      error = failure.message;
    } catch (_) {
      error = older
          ? 'Could not load older mail.'
          : rows.isEmpty
          ? 'Could not load mail.'
          : 'Refresh failed. Showing previous messages.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void select(int? choice) {
    if (choice == null || loading) return;
    if (scroll.hasClients) scroll.jumpTo(0);
    label = choice == -1 ? null : choice;
    initial = false;
    rows.clear();
    next = null;
    refresh(changed: true);
  }

  void open(MailHeader header) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => _Reader(roster, pilot, header)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (denied) {
      return widget.screen.prompt(
        error: error,
        retry: refresh,
        authorize: () async {
          await roster.connectMail(pilot);
          if (active && roster.error == null) await refresh();
        },
      );
    }
    final busy = loading || roster.busy || saving;
    final counts = <int, String>{
      -1: _label('All mail', folders?.unread),
      for (final l in folders?.labels ?? const <MailLabel>[])
        l.id: _label(l.name, l.unread),
    };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              const Icon(Icons.folder_outlined, color: _cyan, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButton<int>(
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  value: label ?? -1,
                  items: [
                    for (final entry in counts.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: busy ? null : select,
                ),
              ),
              IconButton(
                tooltip: enabled
                    ? 'Disable new mail alerts'
                    : 'Enable new mail alerts',
                icon: Icon(
                  enabled
                      ? Icons.notifications_active
                      : Icons.notifications_off_outlined,
                  color: enabled ? _cyan : null,
                ),
                onPressed: busy ? null : () => alerts(!enabled),
              ),
              IconButton(
                tooltip: 'Refresh mail',
                onPressed: busy ? null : refreshNow(refresh),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (loading) const LinearProgressIndicator(minHeight: 2),
        if (alertError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(alertError!, style: _muted),
          ),
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: busy ? null : () => refresh(older: retryOlder),
              child: const Text('Retry'),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: refreshNow(refresh),
            child: ListView.builder(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: rows.length + 1,
              itemBuilder: (context, index) {
                if (index == rows.length) {
                  if (next != null) {
                    return Center(
                      child: TextButton(
                        onPressed: busy ? null : () => refresh(older: true),
                        child: const Text('Load older mail'),
                      ),
                    );
                  }
                  if (!initial && !loading && error == null && rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: Text('No messages in this folder.')),
                    );
                  }
                  return const SizedBox(height: 12);
                }
                final header = rows[index];
                final tags = [
                  for (final l in folders?.labels ?? const <MailLabel>[])
                    if (l.id != label && header.labels.contains(l.id)) l.name,
                ];
                return Material(
                  color: header.unread
                      ? const Color(0xff192e42)
                      : const Color(0xff121f30),
                  child: InkWell(
                    onTap: roster.busy ? null : () => open(header),
                    child: Container(
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: Color(0xff0b111b),
                            width: 2,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            header.unread ? Icons.mail : Icons.drafts_outlined,
                            size: 19,
                            color: header.unread ? _cyan : Colors.white54,
                            semanticLabel: header.unread ? 'Unread' : 'Read',
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        header.from(names),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: _cyan,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (header.sent case final sent?)
                                      Text(
                                        TimeMode.of(context).timestamp(sent),
                                        style: _muted,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  header.subject,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: header.unread
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                if (tags.isNotEmpty)
                                  Text(tags.join(' · '), style: _muted),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  String _label(String name, int? unread) =>
      unread == null || unread == 0 ? name : '$name ($unread unread)';
}

class _Reader extends StatefulWidget {
  const _Reader(this.roster, this.pilot, this.header);
  final CharacterRoster roster;
  final Pilot pilot;
  final MailHeader header;
  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  MailMessage? message;
  Map<int, String> names = {};
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.roster.mailMessage(
        widget.pilot,
        widget.header,
      );
      if (!mounted) return;
      message = result.message;
      names = result.names;
    } on SignInFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not open this message.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('Mail · ${widget.pilot.name}'),
      backgroundColor: const Color(0xff28374e),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.roster,
        builder: (context, _) {
          if (widget.roster.active?.id != widget.pilot.id ||
              !widget.roster.canRead(widget.pilot, PilotAccess.mail)) {
            return const Center(child: Text('Mailbox unavailable.'));
          }
          if (loading) return const Center(child: CircularProgressIndicator());
          final mail = message;
          if (mail == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error ?? 'Message unavailable.'),
                  TextButton(
                    onPressed: widget.roster.busy ? null : load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          final to = mail.recipients
              .map(
                (c) => names[c.id] ?? '${c.kind.replaceAll("_", " ")} #${c.id}',
              )
              .join(', ');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                mail.header.subject,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(
                'From  ${mail.header.from(names)}',
                style: const TextStyle(
                  color: _cyan,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (to.isNotEmpty) Text('To  $to', style: _muted),
              if (mail.header.sent case final sent?)
                Text(TimeMode.of(context).timestamp(sent), style: _muted),
              const Divider(height: 30),
              MailBody(mail.body),
            ],
          );
        },
      ),
    ),
  );
}
