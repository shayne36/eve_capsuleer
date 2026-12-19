import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'local_date.dart';

class CacheStatus extends StatelessWidget {
  const CacheStatus(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final cache = EveCache.device;
    if (cache == null) return child;
    return ValueListenableBuilder(
      valueListenable: cache.notice,
      child: child,
      builder: (context, notice, child) => Column(
        children: [
          if (notice != null)
            Material(
              color: const Color(0xff513d21),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_off, size: 17),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          notice,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: notice != null,
              child: child!,
            ),
          ),
        ],
      ),
    );
  }
}

class CacheSettings extends StatefulWidget {
  const CacheSettings(this.roster, {super.key});
  final CharacterRoster roster;
  @override
  State<CacheSettings> createState() => _CacheSettingsState();
}

class _CacheSettingsState extends State<CacheSettings> {
  List<CacheRow>? rows;
  String? message;
  bool working = false;

  @override
  void initState() {
    super.initState();
    update();
  }

  Future<void> update({bool clear = false}) async {
    if (working) return;
    setState(() {
      working = true;
      message = null;
    });
    try {
      if (clear) {
        if (widget.roster.busy) {
          message = 'Wait for the pilot refresh to finish.';
          return;
        }
        await widget.roster.clearCache();
        PaintingBinding.instance.imageCache.clear();
        message = 'Cache cleared.';
      }
      rows = await widget.roster.esi.cache!.stats();
    } catch (_) {
      message = 'Cache unavailable. Please retry.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> confirm() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear cached data?'),
        content: const Text(
          'Remove downloaded data and images for all pilots. You will need a connection to restore offline copies. Your characters, plans, imported fittings, settings and alerts will stay on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear cache'),
          ),
        ],
      ),
    );
    if (mounted && result == true) await update(clear: true);
  }

  String size(int bytes) => bytes >= 1048576
      ? '${(bytes / 1048576).toStringAsFixed(1)} MB'
      : bytes >= 1024
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '$bytes B';

  @override
  Widget build(BuildContext context) {
    final total = rows?.fold<int>(0, (n, row) => n + (row['size'] as int));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 36),
        Row(
          children: [
            Expanded(
              child: Text(
                'Cache management',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Refresh cache usage',
              onPressed: working ? null : update,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (working) const LinearProgressIndicator(),
        if (total != null)
          Text(
            '${size(total)} saved across all pilots',
            style: const TextStyle(color: Color(0xff83e7f3)),
          ),
        const SizedBox(height: 10),
        for (final row in rows ?? const <CacheRow>[])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row['category'] as String),
                      Text(
                        'Last saved · ${TimeMode.of(context).timestamp(DateTime.fromMillisecondsSinceEpoch(row['saved'] as int))}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xffb4c5d9),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(size(row['size'] as int)),
              ],
            ),
          ),
        if (message != null) Text(message!),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.delete_outline),
          label: const Text('Clear cache'),
          onPressed: working || total == 0 ? null : confirm,
        ),
      ],
    );
  }
}

class EveImage extends StatefulWidget {
  const EveImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.excludeFromSemantics = false,
    required this.errorBuilder,
  });
  final String url;
  final double? width, height;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final bool excludeFromSemantics;
  final ImageErrorWidgetBuilder errorBuilder;

  @override
  State<EveImage> createState() => _EveImageState();
}

class _EveImageState extends State<EveImage> {
  late Future<Uint8List> bytes = load();
  Future<Uint8List> load() async {
    final url = widget.url;
    final result = await EveCache.device!.request(
      0,
      'image/$url',
      () => http.get(Uri.parse(url)).timeout(const Duration(seconds: 12)),
      binary: true,
    );
    if (result.statusCode != 200) throw const CacheMiss();
    return result.bodyBytes;
  }

  @override
  void didUpdateWidget(EveImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url && EveCache.device != null) bytes = load();
  }

  @override
  Widget build(BuildContext context) {
    if (EveCache.device == null) {
      return Image.network(
        widget.url,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        excludeFromSemantics: widget.excludeFromSemantics,
        errorBuilder: widget.errorBuilder,
      );
    }
    return FutureBuilder<Uint8List>(
      key: ValueKey(widget.url),
      future: bytes,
      builder: (context, snap) {
        if (snap.hasError) {
          return widget.errorBuilder(context, snap.error!, snap.stackTrace);
        }
        if (!snap.hasData) {
          return SizedBox(width: widget.width, height: widget.height);
        }
        return Image.memory(
          snap.data!,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          excludeFromSemantics: widget.excludeFromSemantics,
          errorBuilder: widget.errorBuilder,
        );
      },
    );
  }
}
