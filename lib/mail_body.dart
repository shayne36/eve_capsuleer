import 'package:flutter/gestures.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

// Treat mail as untrusted text. Only explicit web destinations may leave the
// app, after showing the complete URL. Never load remote images or scripts.
Uri? mailLink(String? value) {
  if (value == null || value.contains(RegExp(r'[\x00-\x20\\]'))) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !const {'https', 'http'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

class MailBody extends StatefulWidget {
  const MailBody(this.body, {super.key});
  final String body;
  @override
  State<MailBody> createState() => _MailBodyState();
}

class _MailBodyState extends State<MailBody> {
  final links = <Uri, TapGestureRecognizer>{};
  late List<InlineSpan> spans;

  @override
  void initState() {
    super.initState();
    spans = render();
  }

  @override
  void didUpdateWidget(MailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body) {
      clearLinks();
      spans = render();
    }
  }

  void clearLinks() {
    for (final link in links.values) {
      link.dispose();
    }
    links.clear();
  }

  @override
  void dispose() {
    clearLinks();
    super.dispose();
  }

  Future<void> confirm(Uri uri) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open external link?'),
        content: SingleChildScrollView(child: SelectableText(uri.toString())),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open in browser'),
          ),
        ],
      ),
    );
    if (!mounted || open != true) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Display a local error without logging the URL.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this link.')),
      );
    }
  }

  List<InlineSpan> render() {
    final result = <InlineSpan>[];
    void add(String text, TextStyle style, Uri? link) {
      if (text.isEmpty) return;
      final tap = link == null
          ? null
          : links.putIfAbsent(
              link,
              () => TapGestureRecognizer()..onTap = () => confirm(link),
            );
      result.add(
        TextSpan(
          text: text,
          style: link == null
              ? style
              : style.copyWith(
                  color: const Color(0xff83e7f3),
                  decoration: TextDecoration.underline,
                ),
          recognizer: tap,
        ),
      );
    }

    void visit(dom.Node node, TextStyle style, Uri? link, int depth) {
      if (node is dom.Text) {
        add(node.data, style, link);
        return;
      }
      if (node is! dom.Element || depth > 48) return;
      final tag = node.localName;
      if (const {
        'script',
        'style',
        'img',
        'iframe',
        'object',
        'svg',
        'template',
        'head',
      }.contains(tag)) {
        return;
      }
      if (tag == 'br') {
        add('\n', style, null);
        return;
      }
      if (tag == 'a') link = mailLink(node.attributes['href']);
      if (tag == 'li') add('• ', style, null);
      style = switch (tag) {
        'strong' || 'b' => style.copyWith(fontWeight: FontWeight.bold),
        'i' || 'em' => style.copyWith(fontStyle: FontStyle.italic),
        'u' => style.copyWith(decoration: TextDecoration.underline),
        _ => style,
      };
      for (final child in node.nodes) {
        visit(child, style, link, depth + 1);
      }
      if (const {'p', 'div', 'li', 'blockquote'}.contains(tag)) {
        add('\n', style, null);
      }
    }

    for (final node in html.parseFragment(widget.body).nodes) {
      visit(node, const TextStyle(), null, 0);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: Text.rich(
      TextSpan(text: spans.isEmpty ? '(Empty message)' : null, children: spans),
      style: const TextStyle(fontSize: 16, height: 1.45),
    ),
  );
}
