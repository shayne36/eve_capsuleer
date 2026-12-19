import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'local_date.dart';
import 'characters.dart';
import 'cache_widgets.dart';
import 'background_sync.dart';

class TimePreferences extends StatefulWidget {
  const TimePreferences({required this.child, super.key});
  final Widget child;
  @override
  State<TimePreferences> createState() => _TimePreferencesState();
}

class _TimePreferencesState extends State<TimePreferences> {
  static const channel = MethodChannel('eve_capsuleer/time');
  TimeMode mode = TimeMode.local;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    update();
  }

  Future<void> update([TimeMode? choice]) async {
    if (busy || (choice == mode && error == null)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final eve = choice == null
          ? await channel.invokeMethod<bool>('get')
          : await channel.invokeMethod<bool>('set', choice == TimeMode.eve);
      mode = eve == true ? TimeMode.eve : TimeMode.local;
    } on MissingPluginException {
      // Allow Flutter hosts without an Android widget to change session time.
      if (choice != null) {
        mode = choice;
        error = 'Time settings are available for this session only.';
      }
    } on PlatformException {
      error = choice == null
          ? 'Could not read the saved time setting. Select a time to try again.'
          : 'Could not save the time setting. Tap your choice to retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TimeScope(
    mode: mode,
    change: update,
    busy: busy,
    error: error,
    child: widget.child,
  );
}

class TimeSettings extends StatefulWidget {
  const TimeSettings({this.roster, super.key});
  final CharacterRoster? roster;
  @override
  State<TimeSettings> createState() => _TimeSettingsState();
}

class _TimeSettingsState extends State<TimeSettings> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  String offset(DateTime now) {
    final minutes = now.timeZoneOffset.inMinutes;
    final hours = (minutes.abs() ~/ 60).toString().padLeft(2, '0');
    final remainder = (minutes.abs() % 60).toString().padLeft(2, '0');
    return 'UTC${minutes < 0 ? '−' : '+'}$hours:$remainder';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<TimeScope>()!;
    final now = DateTime.now();
    const cyan = Color(0xff83e7f3);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Time display', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text(
            'Choose a clock for all pilots on this device.',
            style: TextStyle(color: Color(0xffb4c5d9)),
          ),
          const SizedBox(height: 18),
          for (final mode in TimeMode.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Semantics(
                selected: settings.mode == mode,
                button: true,
                child: Material(
                  color: settings.mode == mode
                      ? const Color(0xff193447)
                      : const Color(0xff142338),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: settings.mode == mode
                          ? cyan
                          : const Color(0xff28374e),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: settings.busy ? null : () => settings.change(mode),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  mode.label,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                settings.mode == mode
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: settings.mode == mode
                                    ? cyan
                                    : Colors.white54,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            mode.clock(now, seconds: true),
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w500,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            '${mode.calendar(now)} ${mode.convert(now).year} · ${mode == TimeMode.local ? offset(now) : "UTC"}',
                            style: const TextStyle(color: Color(0xffb4c5d9)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (settings.busy) const LinearProgressIndicator(),
          if (settings.error != null)
            Text(
              settings.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 10),
          const Text(
            'This changes timestamps in the app, widget and queue alerts. Wallet history groups entries by the selected clock.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Mining dates stay in UTC. Countdowns and alert delivery times stay the same.',
            style: TextStyle(color: Color(0xffb4c5d9)),
          ),
          const SyncSettings(),
          if (widget.roster?.esi.cache != null) CacheSettings(widget.roster!),
        ],
      ),
    );
  }
}
