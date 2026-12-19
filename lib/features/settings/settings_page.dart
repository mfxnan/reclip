import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/updater/ota_updater.dart';
import '../../services/ai/ai_client.dart';
import '../../services/media/ffmpeg_pipeline.dart';
import '../../services/speech/offline_whisper_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _groqCtrl = TextEditingController();
  final _geminiCtrl = TextEditingController();
  final _ytTokenCtrl = TextEditingController();
  final _fbPageIdCtrl = TextEditingController();
  final _fbTokenCtrl = TextEditingController();
  final _igUserIdCtrl = TextEditingController();
  final _igTokenCtrl = TextEditingController();
  final _ttTokenCtrl = TextEditingController();
  final _metaCookieCtrl = TextEditingController();

  PackageInfo? _pkg;
  bool _checkingUpdate = false;
  double? _downloadProgress;
  bool _testingApi = false;
  bool _updatingYtDlp = false;

  bool _modelReady = false;
  int _modelBytes = 0;
  bool _downloadingModel = false;
  ModelDownloadProgress? _modelProgress;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final pkg = await OtaUpdater.getInstalledPackageInfo();
    final modelReady = await OfflineModelManager.isModelReady();
    final modelBytes = await OfflineModelManager.getTotalModelBytes();
    if (!mounted) return;
    setState(() {
      _groqCtrl.text = prefs.getString('groq_api_key') ?? '';
      _geminiCtrl.text = prefs.getString('gemini_api_key') ?? '';
      _ytTokenCtrl.text = prefs.getString('yt_access_token') ?? '';
      _fbPageIdCtrl.text = prefs.getString('fb_page_id') ?? '';
      _fbTokenCtrl.text = prefs.getString('fb_page_token') ?? '';
      _igUserIdCtrl.text = prefs.getString('ig_user_id') ?? '';
      _igTokenCtrl.text = prefs.getString('ig_access_token') ?? '';
      _ttTokenCtrl.text = prefs.getString('tt_access_token') ?? '';
      _metaCookieCtrl.text = prefs.getString('meta_session_cookie') ?? '';
      _pkg = pkg;
      _modelReady = modelReady;
      _modelBytes = modelBytes;
    });
  }

  Future<void> _saveKeys() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('groq_api_key', _groqCtrl.text.trim());
    await prefs.setString('gemini_api_key', _geminiCtrl.text.trim());
    await prefs.setString('yt_access_token', _ytTokenCtrl.text.trim());
    await prefs.setString('fb_page_id', _fbPageIdCtrl.text.trim());
    await prefs.setString('fb_page_token', _fbTokenCtrl.text.trim());
    await prefs.setString('ig_user_id', _igUserIdCtrl.text.trim());
    await prefs.setString('ig_access_token', _igTokenCtrl.text.trim());
    await prefs.setString('tt_access_token', _ttTokenCtrl.text.trim());
    await prefs.setString('meta_session_cookie', _metaCookieCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Semua API Key, Token & Cookie tersimpan aman di perangkat.')),
    );
  }

  Future<void> _testKey(String provider) async {
    setState(() => _testingApi = true);
    try {
      final msg = provider == 'groq'
          ? await AiClient.testGroqKey(_groqCtrl.text)
          : await AiClient.testGeminiKey(_geminiCtrl.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _testingApi = false);
    }
  }

  Future<void> _updateYtDlp() async {
    setState(() => _updatingYtDlp = true);
    try {
      final res = await FfmpegPipeline.updateAndroidYtDlp();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Status yt-dlp: $res')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update yt-dlp gagal: $e')),
      );
    } finally {
      if (mounted) setState(() => _updatingYtDlp = false);
    }
  }

  Future<void> _downloadOfflineModel() async {
    setState(() {
      _downloadingModel = true;
      _modelProgress = null;
    });
    try {
      await OfflineModelManager.downloadModels(
        onProgress: (p) {
          if (mounted) setState(() => _modelProgress = p);
        },
      );
      final ready = await OfflineModelManager.isModelReady();
      final bytes = await OfflineModelManager.getTotalModelBytes();
      if (!mounted) return;
      setState(() {
        _modelReady = ready;
        _modelBytes = bytes;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Model Whisper Offline siap digunakan!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal unduh model: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadingModel = false);
    }
  }

  Future<void> _deleteOfflineModel() async {
    await OfflineModelManager.deleteModels();
    if (!mounted) return;
    setState(() {
      _modelReady = false;
      _modelBytes = 0;
    });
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
    _ytTokenCtrl.dispose();
    _fbPageIdCtrl.dispose();
    _fbTokenCtrl.dispose();
    _igUserIdCtrl.dispose();
    _igTokenCtrl.dispose();
    _ttTokenCtrl.dispose();
    _metaCookieCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final versionText = _pkg == null
        ? 'Memuat...'
        : 'v${_pkg!.version} (build ${_pkg!.buildNumber}) • ${_pkg!.packageName}';
    final modelMb = (_modelBytes / (1024 * 1024)).toStringAsFixed(1);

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
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _groqCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Groq API Key (console.groq.com)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _testingApi ? null : () => _testKey('groq'),
                      child: const Text('Uji'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _geminiCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Gemini API Key (aistudio.google.com)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _testingApi ? null : () => _testKey('gemini'),
                      child: const Text('Uji'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            title: const Text('Token Publikasi Sosmed (Opsional)'),
            subtitle: const Text('YouTube v3, Meta FB/IG Graph v26, TikTok v2'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              TextField(
                controller: _ytTokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'YouTube OAuth Access Token',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _fbPageIdCtrl,
                decoration: const InputDecoration(
                  labelText: 'Facebook Page ID',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _fbTokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Facebook Page Access Token',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _igUserIdCtrl,
                decoration: const InputDecoration(
                  labelText: 'Instagram Business User ID',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _igTokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Instagram Graph Access Token',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ttTokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'TikTok OAuth Access Token',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            title: const Text('Anti-Limit Download Sosmed (Opsional)'),
            subtitle: const Text('Atasi batas anonim IG/FB/Threads setelah 2–3 video'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              TextField(
                controller: _metaCookieCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Cookie Browser Meta (IG / FB / Threads)',
                  hintText: 'sessionid=...; csrftoken=... (opsional, disimpan lokal)',
                  helperText:
                      'Hanya diisi jika sering terkena limit anonim saat unduh banyak video IG/FB berturut-turut.',
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _saveKeys,
          icon: const Icon(Icons.save),
          label: const Text('Simpan Semua Key, Token & Cookie'),
        ),
        const SizedBox(height: 12),
        if (!kIsWeb && Platform.isAndroid) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.video_settings),
              title: const Text('Mesin Download YouTube (yt-dlp)'),
              subtitle: const Text('Perbarui yt-dlp jika download YouTube gagal karena perubahan server.'),
              trailing: FilledButton.tonal(
                onPressed: _updatingYtDlp ? null : _updateYtDlp,
                child: Text(_updatingYtDlp ? '...' : 'Update yt-dlp'),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Whisper Offline (Sherpa-ONNX + Silero VAD)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  _modelReady
                      ? 'Status: Siap offline ($modelMb MB tersimpan).'
                      : 'Status: Belum diunduh (~110 MB, 100% gratis tanpa kuota).',
                ),
                if (_downloadingModel && _modelProgress != null) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _modelProgress!.overallProgress),
                  const SizedBox(height: 4),
                  Text(
                    'Mengunduh ${_modelProgress!.fileName} (${(_modelProgress!.overallProgress * 100).round()}%)',
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _downloadingModel ? null : _downloadOfflineModel,
                      icon: const Icon(Icons.download),
                      label: Text(_modelReady ? 'Periksa / Lengkapi' : 'Unduh Model Offline'),
                    ),
                    if (_modelReady) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _downloadingModel ? null : _deleteOfflineModel,
                        child: const Text('Hapus'),
                      ),
                    ],
                  ],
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
            else if (!kIsWeb &&
                Platform.isWindows &&
                (release.windowsSetupUrl != null || release.windowsPortableUrl != null))
              FilledButton(
                onPressed: () => launchUrl(
                  Uri.parse(
                    release.windowsSetupUrl ?? release.windowsPortableUrl ?? release.htmlUrl,
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Unduh Update (.exe)'),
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
