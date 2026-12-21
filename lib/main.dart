import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'characters.dart';
import 'eve_cache.dart';
import 'cache_widgets.dart';
import 'background_sync.dart';
import 'character_navigation.dart';
import 'eve_sso.dart';
import 'manage_characters.dart';
import 'dashboard.dart';
import 'item_database.dart';
import 'routes.dart';
import 'queue_tools.dart' show syncQueueTools;
import 'server_panel.dart';
import 'time_settings.dart';

void main() {
  runApp(const EveCapsuleer());
}

@pragma('vm:entry-point')
Future<void> backgroundSync() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = http.Client();
  final roster = CharacterRoster(
    EveSso(client),
    Esi(client, cache: EveCache.device),
  );
  try {
    await runWorker(roster);
  } finally {
    roster.dispose();
    client.close();
  }
}

class EveCapsuleer extends StatelessWidget {
  const EveCapsuleer({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EVE Capsuleer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.cyan,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B111B),
        useMaterial3: true,
      ),
      builder: (context, child) => TimePreferences(child: CacheStatus(child!)),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key, this.characters});
  final CharacterRoster? characters;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final client = http.Client();
  late final CharacterRoster characters;
  final published = <int, Future<List<Training>?>>{};

  @override
  void initState() {
    super.initState();
    characters =
        widget.characters ??
        CharacterRoster(EveSso(client), Esi(client, cache: EveCache.device));
    characters.addListener(_syncQueue);
    attachSync(characters, published);
  }

  void _syncQueue() => syncQueueTools(characters, published: published);

  @override
  void dispose() {
    detachSync();
    characters.removeListener(_syncQueue);
    if (widget.characters == null) characters.dispose();
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    drawer: Drawer(child: SafeArea(child: MoreScreen(characters))),
    appBar: AppBar(
      backgroundColor: homeBar,
      title: const Text('EVE Capsuleer'),
      actions: [
        IconButton(
          tooltip: 'Manage characters',
          icon: const Icon(Icons.person_add_alt_1_outlined),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Manage Characters')),
                body: ManageCharacters(characters),
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: characters,
          builder: (context, _) => IconButton(
            tooltip: 'Refresh pilots',
            icon: const Icon(Icons.refresh),
            onPressed: characters.busy
                ? null
                : () {
                    characters.esi.server.refresh();
                    if (characters.ready) {
                      characters.refreshHome();
                    } else {
                      characters.load();
                    }
                  },
          ),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: characters,
      builder: (context, _) => Dashboard(characters),
    ),
  );
}

const fenrisNotice =
    '© 2014 Fenris Creations hf. All rights reserved. “EVE”, “EVE Online”, “CCP”, and all '
    'related logos and images are trademarks or registered trademarks of Fenris Creations hf.';

class _CopyrightNotices extends StatelessWidget {
  const _CopyrightNotices();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('EVE Capsuleer', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'EVE Capsuleer is an independent third-party companion app. '
        'Fenris Creations does not endorse or sponsor it.',
      ),
      const SizedBox(height: 24),
      Text('EVE Online', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'Fenris Creations hf. owns the EVE Online game data, artwork, and related materials '
        'used in this app, including derivative works of those materials.',
      ),
      const SizedBox(height: 16),
      const SelectableText(fenrisNotice),
    ],
  );
}

class MoreScreen extends StatelessWidget {
  const MoreScreen(this.characters, {super.key});
  final CharacterRoster characters;

  @override
  Widget build(BuildContext context) {
    final items = <String, IconData>{
      'Manage Characters': Icons.people,
      PilotTool.database.title: PilotTool.database.icon,
      PilotTool.routes.title: PilotTool.routes.icon,
      'Server status': Icons.dns_outlined,
      'Settings': Icons.settings,
      'Copyright and trademarks': Icons.copyright,
    };

    return ListView(
      children: items.entries.map((item) {
        return ListTile(
          minTileHeight: 48,
          leading: Icon(item.value),
          title: Text(item.key),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            Scaffold.of(context).closeDrawer();
            if (item.key == 'Server status') {
              openServerStatus(context, characters.esi.server);
              return;
            }
            if (item.key == PilotTool.routes.title) {
              openRoutes(context, characters);
              return;
            }
            if (item.key == PilotTool.database.title) {
              openDatabase(context, characters);
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => Scaffold(
                  appBar: AppBar(title: Text(item.key)),
                  body: switch (item.key) {
                    'Manage Characters' => ManageCharacters(characters),
                    'Settings' => TimeSettings(roster: characters),
                    'Copyright and trademarks' => const _CopyrightNotices(),
                    _ => throw StateError('Unknown menu item'),
                  },
                ),
              ),
            );
          },
        );
      }).toList(),
    );
  }
}
