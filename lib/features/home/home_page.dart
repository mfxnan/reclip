import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/reclip_db.dart';
import '../../core/updater/ota_updater.dart';
import '../../services/ai/ai_client.dart';
import '../../services/media/ffmpeg_pipeline.dart';
import '../../services/speech/offline_whisper_service.dart';

class HomePage extends StatefulWidget {
  final ReleaseInfo? availableUpdate;
  final VoidCallback onOpenUpdateDialog;
  final VoidCallback onClipsCreated;

  const HomePage({
    super.key,
    required this.availableUpdate,
    required this.onOpenUpdateDialog,
    required this.onClipsCreated,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _urlCtrl = TextEditingController();
  String _speechEngine = 'groq'; // 'groq' | 'offline'
  String _aiProvider = 'gemini';
  String _framingMode = 'blur_bg';
  String _subtitlePreset = 'bold_pop';
  bool _isRunning = false;
  String _statusText = 'Siap memproses video YouTube atau file lokal.';
  double? _progress;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLocalVideo() async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    if (files.isEmpty || files.first.path == null) return;
    final path = files.first.path!;
    final title = files.first.name;
    await _runPipeline(sourceTitle: title, localVideoPath: path);
  }

  Future<void> _startFromUrl() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tempel link video YouTube terlebih dahulu.')),
      );
      return;
    }
    await _runPipeline(youtubeUrl: url);
  }

  Future<void> _runPipeline({
    String? youtubeUrl,
    String? localVideoPath,
    String? sourceTitle,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final groqKey = prefs.getString('groq_api_key')?.trim() ?? '';
    final geminiKey = prefs.getString('gemini_api_key')?.trim() ?? '';

    if (_speechEngine == 'groq' && groqKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Simpan Groq API Key di Pengaturan atau ganti ke Whisper Offline.'),
        ),
      );
      return;
    }
    if (_speechEngine == 'offline' && !await OfflineModelManager.isModelReady()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unduh Model Whisper Offline di tab Pengaturan terlebih dahulu.'),
        ),
      );
      return;
    }
    if (_aiProvider == 'gemini' && geminiKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Simpan Gemini API Key (gratis) di Pengaturan atau ganti ke Groq LLM.'),
        ),
      );
      return;
    }
    if (_aiProvider == 'groq' && groqKey.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Simpan Groq API Key di Pengaturan.')),
      );
      return;
    }

    setState(() {
      _isRunning = true;
      _progress = 0.05;
      _statusText = youtubeUrl != null
          ? 'Mengunduh video YouTube...'
          : 'Menyiapkan video lokal...';
    });

    try {
      String videoPath;
      String title;
      if (youtubeUrl != null) {
        final dl = await FfmpegPipeline.downloadYouTubeVideo(
          youtubeUrl,
          onProgress: (p) {
            if (mounted) setState(() => _progress = p * 0.35);
          },
        );
        videoPath = dl.filePath;
        title = dl.title;
      } else {
        videoPath = localVideoPath!;
        title = sourceTitle ?? 'Video Lokal';
      }

      final List<TranscriptSegment> segments;
      if (_speechEngine == 'offline') {
        if (!mounted) return;
        setState(() {
          _progress = 0.45;
          _statusText = 'Mengekstrak audio WAV 16kHz untuk Whisper offline...';
        });
        final wavPath = await FfmpegPipeline.extractMono16kWav(videoPath);

        if (!mounted) return;
        setState(() {
          _progress = 0.58;
          _statusText = 'Transkripsi lokal (Silero VAD + Whisper Tiny)...';
        });
        segments = await OfflineWhisperService.transcribeWav(wavPath: wavPath);
      } else {
        if (!mounted) return;
        setState(() {
          _progress = 0.45;
          _statusText = 'Mengekstrak audio 16kHz (FFmpeg)...';
        });
        final audioPath = await FfmpegPipeline.extractMono16kAudio(videoPath);

        if (!mounted) return;
        setState(() {
          _progress = 0.6;
          _statusText = 'Transkripsi ucapan via Groq Whisper Turbo...';
        });
        segments = await AiClient.transcribeWithGroq(
          audioPath: audioPath,
          groqApiKey: groqKey,
        );
      }

      if (segments.isEmpty) {
        throw Exception('Tidak ada ucapan yang berhasil dikenali dari audio.');
      }

      if (!mounted) return;
      setState(() {
        _progress = 0.78;
        _statusText = 'Memilih momen viral 30–89 detik dengan AI...';
      });
      final moments = await AiClient.analyzeMoments(
        segments: segments,
        provider: _aiProvider,
        apiKey: _aiProvider == 'gemini' ? geminiKey : groqKey,
      );

      if (moments.isEmpty) {
        throw Exception('AI tidak menemukan segmen utuh 30–89 detik pada video ini.');
      }

      final segmentsJson = ClipRecord.encodeSegments(segments);
      for (var i = 0; i < moments.length; i++) {
        final m = moments[i];
        if (!mounted) return;
        setState(() {
          _progress = 0.8 + (0.2 * (i / moments.length));
          _statusText = 'Merender klip ${i + 1}/${moments.length} (9:16 + ASS)...';
        });

        final outPath = await FfmpegPipeline.renderClip(
          sourcePath: videoPath,
          startSec: m.startSec,
          endSec: m.endSec,
          framingMode: _framingMode,
          subtitlePreset: _subtitlePreset,
          headline: m.headline,
          segments: segments,
        );

        await ReclipDb.instance.insertClip(
          ClipRecord(
            sourceTitle: title,
            sourcePath: videoPath,
            startSec: m.startSec,
            endSec: m.endSec,
            viralScore: m.viralScore,
            headline: m.headline,
            caption: m.caption,
            hashtags: m.hashtags,
            framingMode: _framingMode,
            subtitlePreset: _subtitlePreset,
            segmentsJson: segmentsJson,
            renderedPath: outPath,
            status: 'rendered',
            createdAt: DateTime.now().toIso8601String(),
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _statusText = 'Selesai! ${moments.length} klip siap di tab Studio.';
      });
      widget.onClipsCreated();
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusText = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _isRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.availableUpdate;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (update != null)
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.system_update),
              title: Text('Update v${update.versionName} tersedia!'),
              subtitle: const Text('Tap untuk lihat perubahan & timpa update tanpa uninstall.'),
              trailing: FilledButton(
                onPressed: widget.onOpenUpdateDialog,
                child: const Text('Update'),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Buat Klip Viral Otomatis',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Link Video YouTube',
                    hintText: 'https://www.youtube.com/watch?v=...',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _speechEngine,
                  decoration: const InputDecoration(
                    labelText: 'Mesin Transkripsi (Speech-to-Text)',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'groq',
                      child: Text('Groq Whisper Turbo (Online Gratis)'),
                    ),
                    DropdownMenuItem(
                      value: 'offline',
                      child: Text('Whisper Tiny Offline (Tanpa Internet)'),
                    ),
                  ],
                  onChanged: _isRunning
                      ? null
                      : (v) => setState(() => _speechEngine = v ?? 'groq'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _aiProvider,
                        decoration: const InputDecoration(
                          labelText: 'AI Otak (Gratis)',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'gemini', child: Text('Gemini 2.5 Flash')),
                          DropdownMenuItem(value: 'groq', child: Text('Groq Llama 3.3 70B')),
                        ],
                        onChanged: _isRunning
                            ? null
                            : (v) => setState(() => _aiProvider = v ?? 'gemini'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _framingMode,
                        decoration: const InputDecoration(
                          labelText: 'Framing 9:16',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'blur_bg', child: Text('Blur Background')),
                          DropdownMenuItem(value: 'smart_crop', child: Text('Smart Face Crop')),
                        ],
                        onChanged: _isRunning
                            ? null
                            : (v) => setState(() => _framingMode = v ?? 'blur_bg'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _subtitlePreset,
                  decoration: const InputDecoration(
                    labelText: 'Gaya Subtitle (.ass)',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'bold_pop', child: Text('Bold Pop (Kuning)')),
                    DropdownMenuItem(value: 'classic', child: Text('Klasik (Putih Tebal)')),
                    DropdownMenuItem(value: 'minimal', child: Text('Minimalis')),
                  ],
                  onChanged: _isRunning
                      ? null
                      : (v) => setState(() => _subtitlePreset = v ?? 'bold_pop'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isRunning ? null : _startFromUrl,
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Proses URL'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: _isRunning ? null : _pickLocalVideo,
                      icon: const Icon(Icons.video_file_outlined),
                      label: const Text('File Lokal'),
                    ),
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
                Text('Status Pipeline', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                if (_progress != null) ...[
                  LinearProgressIndicator(value: _isRunning ? _progress : 1.0),
                  const SizedBox(height: 8),
                ],
                Text(_statusText),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
