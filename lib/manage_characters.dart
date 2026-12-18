import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart' show callback;

class ManageCharacters extends StatelessWidget {
  const ManageCharacters(this.characters, {super.key});
  final CharacterRoster characters;

  Future<void> _forget(BuildContext context, Pilot pilot) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${pilot.name}?'),
        content: const Text(
          'This removes the saved sign-in from this device. You can sign in again later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) await characters.remove(pilot.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: characters,
    builder: (context, _) {
      final c = characters;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (c.busy) const LinearProgressIndicator(),
          if (c.error != null)
            Text(
              c.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!c.ready && !c.busy)
            TextButton(onPressed: c.load, child: const Text('Retry')),
          if (!c.configured)
            const SelectableText(
              'Sign-in needs a CCP client ID. Follow the setup steps in README.md and restart with EVE_CLIENT_ID.\n\nCallback URI\n$callback',
            )
          else ...[
            const Text(
              'Sign in once per character. EVE will ask for read-only access to skills.',
            ),
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: c.busy || !c.ready ? null : c.add,
                child: Image.asset(
                  'assets/eve-login.png',
                  width: 270,
                  height: 45,
                  semanticLabel: 'Log in with EVE Online',
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (final p in c.pilots)
              Card(
                child: ListTile(
                  selected: c.active == p,
                  leading: Icon(
                    c.active == p ? Icons.check_circle : Icons.person_outline,
                  ),
                  title: Text(p.name),
                  subtitle: Text(
                    c.active == p ? 'Active character' : 'Tap to switch',
                  ),
                  onTap: c.busy || c.active == p ? null : () => c.select(p.id),
                  trailing: IconButton(
                    tooltip: 'Remove ${p.name}',
                    onPressed: c.busy ? null : () => _forget(context, p),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );
}
