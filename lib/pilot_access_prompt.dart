import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';

class PilotAccessPrompt extends StatelessWidget {
  const PilotAccessPrompt({
    super.key,
    required this.roster,
    required this.access,
    required this.icon,
    required this.title,
    required this.description,
    required this.authorize,
    this.error,
    this.retry,
  });

  final CharacterRoster roster;
  final Set<PilotAccess> access;
  final IconData icon;
  final String title, description;
  final String? error;
  final VoidCallback authorize;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xff83e7f3);
    final message = roster.error ?? error;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Icon(icon, size: 48, color: cyan),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(description),
        const SizedBox(height: 12),
        const Text('Read-only access', style: TextStyle(color: cyan)),
        for (final permission in access)
          Text(
            permission.scope,
            style: const TextStyle(color: Color(0xffb4c5d9), fontSize: 13),
          ),
        const SizedBox(height: 16),
        if (roster.busy)
          const LinearProgressIndicator()
        else ...[
          if (message != null)
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          FilledButton(
            onPressed: authorize,
            child: const Text('Authorize with EVE'),
          ),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Retry')),
        ],
      ],
    );
  }
}
