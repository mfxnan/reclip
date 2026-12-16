import 'package:material_ui/material_ui.dart';

import 'core/updater/ota_updater.dart';
import 'features/home/home_page.dart';
import 'features/schedule/schedule_page.dart';
import 'features/settings/settings_page.dart';
import 'features/studio/studio_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ReclipApp());
}

class ReclipApp extends StatelessWidget {
  const ReclipApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Reclip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF6750A4),
        brightness: Brightness.dark,
      ),
      home: const ReclipShell(),
    );
  }
}

class ReclipShell extends StatefulWidget {
  const ReclipShell({super.key});

  @override
  State<ReclipShell> createState() => _ReclipShellState();
}

class _ReclipShellState extends State<ReclipShell> {
  int _index = 0;
  ReleaseInfo? _availableUpdate;
  int _studioRefreshToken = 0;

  @override
  void initState() {
    super.initState();
    _checkOtaSilently();
  }

  Future<void> _checkOtaSilently() async {
    try {
      final pkg = await OtaUpdater.getInstalledPackageInfo();
      final latest = await OtaUpdater.fetchLatestRelease();
      final currentCode = int.tryParse(pkg.buildNumber) ?? 1;
      if (latest != null && latest.isNewerThan(pkg.version, currentCode) && mounted) {
        setState(() => _availableUpdate = latest);
      }
    } catch (_) {
      // Ignore offline check failures on startup
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(
        availableUpdate: _availableUpdate,
        onOpenUpdateDialog: () {
          if (_availableUpdate != null) {
            showUpdateDialog(context, release: _availableUpdate!, isNewer: true);
          }
        },
        onClipsCreated: () => setState(() {
          _studioRefreshToken++;
          _index = 1;
        }),
      ),
      StudioPage(key: ValueKey('studio-$_studioRefreshToken')),
      const SchedulePage(),
      const SettingsPage(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reclip Studio'),
        centerTitle: false,
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Beranda'),
          NavigationDestination(icon: Icon(Icons.movie_creation_outlined), selectedIcon: Icon(Icons.movie_creation), label: 'Studio'),
          NavigationDestination(icon: Icon(Icons.schedule_outlined), selectedIcon: Icon(Icons.schedule), label: 'Jadwal'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Pengaturan'),
        ],
      ),
    );
  }
}
