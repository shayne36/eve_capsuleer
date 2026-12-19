import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'characters.dart';
import 'eve_sso.dart';
import 'manage_characters.dart';
import 'skills.dart';
import 'skill_level_boxes.dart';
import 'queue_tools.dart';
import 'training.dart';

void main() {
  runApp(const EveCapsuleer());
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
  int selectedIndex = 0;
  final client = http.Client();
  late final CharacterRoster characters;

  @override
  void initState() {
    super.initState();
    characters =
        widget.characters ?? CharacterRoster(EveSso(client), Esi(client));
    characters.addListener(_syncQueue);
    characters.load();
  }

  void _syncQueue() => syncQueueTools(characters);

  @override
  void dispose() {
    characters.removeListener(_syncQueue);
    if (widget.characters == null) characters.dispose();
    client.close();
    super.dispose();
  }

  final titles = ['EVE Capsuleer', 'Skills', 'Wallet', 'Assets', 'More'];

  @override
  Widget build(BuildContext context) {
    final pages = [
      ListenableBuilder(
        listenable: characters,
        builder: (context, _) => Dashboard(characters),
      ),
      ListenableBuilder(
        listenable: characters,
        builder: (context, _) =>
            SkillsScreen(characters, key: ValueKey(characters.active?.id)),
      ),
      const PlaceholderScreen(title: 'Wallet and Transactions'),
      const PlaceholderScreen(title: 'Character Assets'),
      MoreScreen(characters),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[selectedIndex]),
        actions: [
          if (selectedIndex == 1)
            IconButton(
              tooltip: 'Skill plans',
              icon: const Icon(Icons.playlist_add_check),
              onPressed: () => openPlans(context, characters),
            ),
        ],
      ),
      body: pages[selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            label: 'Skills',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Wallet',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Assets',
          ),
          NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
        ],
      ),
    );
  }
}

class Dashboard extends StatelessWidget {
  const Dashboard(this.characters, {super.key});
  final CharacterRoster characters;

  @override
  Widget build(BuildContext context) {
    final pilot = characters.active;
    if (!characters.ready && characters.busy) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const CircleAvatar(
            radius: 28,
            child: Icon(Icons.person, size: 32),
          ),
          title: Text(pilot?.name ?? 'Demo Capsuleer'),
          subtitle: Text(
            pilot == null ? 'Sample character' : 'Active character',
          ),
          trailing: pilot == null
              ? null
              : IconButton(
                  tooltip: 'Refresh skills',
                  onPressed: characters.busy ? null : characters.reload,
                  icon: const Icon(Icons.refresh),
                ),
        ),
        const SizedBox(height: 16),
        if (pilot != null) ...[
          if (characters.busy) const LinearProgressIndicator(),
          InfoCard(
            title: 'Total Skill Points',
            value: characters.points == null
                ? 'Unavailable'
                : formatSkillPoints(characters.points!),
            icon: Icons.school,
          ),
          if (characters.error != null) Text(characters.error!),
          TrainingCard(characters),
        ] else ...[
          const InfoCard(
            title: 'Wallet Balance',
            value: '4.82 Billion ISK',
            icon: Icons.account_balance_wallet,
          ),
          const InfoCard(
            title: 'Total Skill Points',
            value: '85,240,182 SP',
            icon: Icons.school,
          ),
          TrainingCard(characters),
          const InfoCard(
            title: 'Industry Jobs',
            value: '4 Active Jobs',
            icon: Icons.factory,
          ),
          const InfoCard(
            title: 'Market Orders',
            value: '12 Active Orders',
            icon: Icons.show_chart,
          ),
        ],
      ],
    );
  }
}

class InfoCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const InfoCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: Icon(icon, color: Colors.cyan),
        title: Text(title),
        subtitle: Text(
          value,
          style: const TextStyle(fontSize: 20, color: Colors.cyanAccent),
        ),
      ),
    );
  }
}

class PlaceholderScreen extends StatelessWidget {
  final String title;

  const PlaceholderScreen({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title, style: const TextStyle(fontSize: 24)),
          const SizedBox(height: 12),
          const Text('Coming soon'),
        ],
      ),
    );
  }
}

class MoreScreen extends StatelessWidget {
  const MoreScreen(this.characters, {super.key});
  final CharacterRoster characters;

  @override
  Widget build(BuildContext context) {
    final items = <String, IconData>{
      'Manage Characters': Icons.people,
      'Skill plans': Icons.playlist_add_check,
      'Queue alerts & widget': Icons.notifications,
      'Industry': Icons.factory,
      'Market Orders': Icons.show_chart,
      'Contracts': Icons.description,
      'Clones and Implants': Icons.memory,
      'Settings': Icons.settings,
    };

    return ListView(
      children: items.entries.map((item) {
        return ListTile(
          leading: Icon(item.value),
          title: Text(item.key),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            if (item.key == 'Skill plans') {
              openPlans(context, characters);
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => Scaffold(
                  appBar: AppBar(title: Text(item.key)),
                  body: switch (item.key) {
                    'Manage Characters' => ManageCharacters(characters),
                    'Queue alerts & widget' => QueueTools(characters),
                    _ => PlaceholderScreen(title: item.key),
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
