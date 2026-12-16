import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/updater/ota_updater.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _groqCtrl = TextEditingController();
  final _geminiCtrl = TextEditingController();
  PackageInfo? _pkg;
  bool _checkingUpdate = false;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final pkg = await OtaUpdater.getInstalledPackageInfo();
    if (!mounted) return;
    setState(() {
      _groqCtrl.text = prefs.getString('groq_api_key') ?? '';
      _geminiCtrl.text = prefs.getString('gemini_api_key') ?? '';
      _pkg = pkg;
    });
  }

  Future<void> _saveKeys() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('groq_api_key', _groqCtrl.text.trim());
    await prefs.setString('gemini_api_key', _geminiCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('API Key tersimpan di perangkat.')),
    );
  }

  Future<void> _checkUpdates() async {
    setState(() => _checkingUpdate = true);
    try {
      final latest = await OtaUpdater.fetchLatestRelease();
      final pkg = _pkg ?? await OtaUpdater.getInstalledPackageInfo();
      final currentCode = int.tryParse(pkg.buildNumber) ?? 1;

      if (!mounted) return;
      if (latest == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Belum ada GitHub Release yang diterbitkan.')),
        );
        return;
      }

      final hasNewer = latest.isNewerThan(pkg.version, currentCode);
      await showUpdateDialog(
        context,
        release: latest,
        isNewer: hasNewer,
        onDownloadProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _checkingUpdate = false;
          _downloadProgress = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _groqCtrl.dispose();
    _geminiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final versionText = _pkg == null
        ? 'Memuat...'
        : 'v${_pkg!.version} (build ${_pkg!.buildNumber}) • ${_pkg!.packageName}';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('API Key AI Gratis', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                TextField(
                  controller: _groqCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Groq API Key (console.groq.com)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _geminiCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Gemini API Key (aistudio.google.com)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _saveKeys,
                  icon: const Icon(Icons.save),
                  label: const Text('Simpan API Key'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pembaruan Aplikasi (OTA)', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(versionText),
                const SizedBox(height: 12),
                if (_downloadProgress != null) ...[
                  LinearProgressIndicator(value: _downloadProgress),
                  const SizedBox(height: 8),
                ],
                FilledButton.tonalIcon(
                  onPressed: _checkingUpdate ? null : _checkUpdates,
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(_checkingUpdate ? 'Memeriksa...' : 'Cek Update (GitHub Releases)'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> showUpdateDialog(
  BuildContext context, {
  required ReleaseInfo release,
  required bool isNewer,
  void Function(double progress)? onDownloadProgress,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var installing = false;
      var progress = 0.0;
      return StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            isNewer
                ? 'Update Baru v${release.versionName}'
                : 'Versi Terbaru Sudah Terpasang (v${release.versionName})',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Apa yang Baru:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(release.releaseNotes),
                if (installing) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 4),
                  Text('Mengunduh ${(progress * 100).round()}%...'),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
            if (!kIsWeb && Platform.isAndroid && release.apkDownloadUrl != null)
              FilledButton(
                onPressed: installing
                    ? null
                    : () async {
                        final allowed = await OtaUpdater.canInstallAndroidPackages();
                        if (!allowed) {
                          await OtaUpdater.openInstallPermissionSettings();
                          return;
                        }
                        setDialogState(() => installing = true);
                        try {
                          await OtaUpdater.downloadAndInstallAndroidApk(
                            release,
                            onProgress: (p) {
                              setDialogState(() => progress = p);
                              onDownloadProgress?.call(p);
                            },
                          );
                        } catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text('Gagal update: $e')),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDialogState(() => installing = false);
                        }
                      },
                child: const Text('Timpa Update Sekarang'),
              )
            else
              FilledButton(
                onPressed: () => launchUrl(
                  Uri.parse(release.ipaDownloadUrl ?? release.htmlUrl),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Buka GitHub Release'),
              ),
          ],
        ),
      );
    },
  );
}
