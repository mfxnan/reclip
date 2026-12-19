import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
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
  final _searchCtrl = TextEditingController();
  final _manualStartCtrl = TextEditingController(text: '0');
  final _manualDurCtrl = TextEditingController(text: '45');
  final _manualHeadlineCtrl = TextEditingController();

  String _mode = 'ai'; // 'ai' | 'manual' | 'download'
  String _speechEngine = 'groq'; // 'groq' | 'offline'
  String _aiProvider = 'gemini';
  String _audioLang = 'auto'; // 'auto' | 'id' | 'en'
  String _subtitleLang = 'id'; // 'id' | 'original' | 'en'
  String _framingMode = 'blur_bg';
  String _subtitlePreset = 'bold_pop';

  bool _searching = false;
  List<YouTubeSearchItem> _searchResults = [];
  List<TranscriptSegment> _manualSrtSegments = [];
  String? _manualSrtName;

  bool _isRunning = false;
  String _statusText =
      'Tempel link YouTube, TikTok, IG, FB, Threads, atau pilih file lokal.';
  double? _progress;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _searchCtrl.dispose();
    _manualStartCtrl.dispose();
    _manualDurCtrl.dispose();
    _manualHeadlineCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteUrl() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard kosong. Salin link video dulu.')),
      );
      return;
    }
    final cleanUrl = FfmpegPipeline.extractFirstUrl(raw);
    setState(() {
      _urlCtrl.text = cleanUrl;
      _urlCtrl.selection = TextSelection.collapsed(offset: cleanUrl.length);
    });
  }

  void _clearUrl() {
    setState(() => _urlCtrl.clear());
  }

  Future<void> _searchYouTube() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _searchResults = [];
    });
    try {
      final results = await FfmpegPipeline.searchYouTube(q);
      if (!mounted) return;
      setState(() => _searchResults = results);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Pencarian gagal: $e')),
      );
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _pickManualSrt() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['srt'],
    );
    if (files.isEmpty || files.first.path == null) return;
    final content = await File(files.first.path!).readAsString();
    final parsed = AiClient.parseSrt(content);
    if (!mounted) return;
    setState(() {
      _manualSrtSegments = parsed;
      _manualSrtName = '${files.first.name} (${parsed.length} baris)';
    });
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
        const SnackBar(
          content: Text(
            'Tempel link video YouTube, TikTok, Instagram, Facebook, atau Threads terlebih dahulu.',
          ),
        ),
      );
      return;
    }
    await _runPipeline(sourceUrl: url);
  }

  Future<void> _runPipeline({
    String? sourceUrl,
    String? localVideoPath,
    String? sourceTitle,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final groqKey = prefs.getString('groq_api_key')?.trim() ?? '';
    final geminiKey = prefs.getString('gemini_api_key')?.trim() ?? '';

    if (_mode == 'ai') {
      if (_speechEngine == 'groq' && groqKey.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Simpan Groq API Key di Pengaturan, atau pakai mode Potong Manual / Whisper Offline.'),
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
            content: Text('Simpan Gemini API Key di Pengaturan, atau pakai mode Potong Manual.'),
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
    }

    final detectedPlatform = sourceUrl != null
        ? FfmpegPipeline.detectVideoPlatform(sourceUrl)
        : SocialVideoPlatform.unknown;
    final platformName = FfmpegPipeline.platformLabel(detectedPlatform);

    setState(() {
      _isRunning = true;
      _progress = 0.05;
      _statusText = sourceUrl != null
          ? 'Mengunduh video $platformName...'
          : 'Menyiapkan video lokal...';
    });

    try {
      String videoPath;
      String title;
      if (sourceUrl != null) {
        final dl = await FfmpegPipeline.downloadVideo(
          sourceUrl,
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

      if (_mode == 'download') {
        final dur = double.tryParse(_manualDurCtrl.text.trim()) ?? 60.0;
        await ReclipDb.instance.insertClip(
          ClipRecord(
            sourceTitle: title,
            sourcePath: videoPath,
            startSec: 0,
            endSec: dur,
            viralScore: 100,
            headline: title,
            caption: 'Video sumber diunduh dari $platformName.',
            hashtags: '#reclip',
            framingMode: _framingMode,
            subtitlePreset: _subtitlePreset,
            renderedPath: videoPath,
            status: 'rendered',
            createdAt: DateTime.now().toIso8601String(),
          ),
        );
        if (!mounted) return;
        setState(() {
          _progress = 1.0;
          _statusText = 'Berhasil mengunduh "$title"! Tersedia di tab Studio.';
        });
        widget.onClipsCreated();
        return;
      }

      if (_mode == 'manual') {
        final startSec =
            (double.tryParse(_manualStartCtrl.text.trim()) ?? 0.0).clamp(0.0, 36000.0);
        final durSec =
            (double.tryParse(_manualDurCtrl.text.trim()) ?? 45.0).clamp(5.0, 180.0);
        final endSec = startSec + durSec;
        final headline = _manualHeadlineCtrl.text.trim();

        if (!mounted) return;
        setState(() {
          _progress = 0.7;
          _statusText = 'Merender klip manual 9:16 (${durSec.round()}s)...';
        });

        final outPath = await FfmpegPipeline.renderClip(
          sourcePath: videoPath,
          startSec: startSec,
          endSec: endSec,
          framingMode: _framingMode,
          subtitlePreset: _subtitlePreset,
          headline: headline,
          segments: _manualSrtSegments,
        );

        await ReclipDb.instance.insertClip(
          ClipRecord(
            sourceTitle: title,
            sourcePath: videoPath,
            startSec: startSec,
            endSec: endSec,
            viralScore: 90,
            headline: headline.isNotEmpty ? headline : title,
            caption: 'Klip manual ${durSec.round()} detik',
            hashtags: '#reclip #shorts',
            framingMode: _framingMode,
            subtitlePreset: _subtitlePreset,
            segmentsJson: ClipRecord.encodeSegments(_manualSrtSegments),
            renderedPath: outPath,
            status: 'rendered',
            createdAt: DateTime.now().toIso8601String(),
          ),
        );

        if (!mounted) return;
        setState(() {
          _progress = 1.0;
          _statusText = 'Selesai! Klip manual siap di tab Studio.';
        });
        widget.onClipsCreated();
        return;
      }

      // Mode AI Auto-Clip
      List<TranscriptSegment> segments;
      if (_speechEngine == 'offline') {
        if (!mounted) return;
        setState(() {
          _progress = 0.45;
          _statusText = 'Mengekstrak audio WAV 16kHz untuk Whisper offline...';
        });
        final wavPath = await FfmpegPipeline.extractMono16kWav(videoPath);

        if (!mounted) return;
        setState(() {
          _progress = 0.56;
          _statusText = 'Transkripsi lokal (Silero VAD + Whisper Tiny)...';
        });
        segments = await OfflineWhisperService.transcribeWav(
          wavPath: wavPath,
          language: _audioLang,
        );
      } else {
        if (!mounted) return;
        setState(() {
          _progress = 0.45;
          _statusText = 'Mengekstrak audio AAC 16kHz (FFmpeg)...';
        });
        final audioPath = await FfmpegPipeline.extractMono16kAudio(videoPath);

        if (!mounted) return;
        setState(() {
          _progress = 0.56;
          _statusText = 'Transkripsi ucapan via Groq Whisper Turbo...';
        });
        segments = await AiClient.transcribeWithGroq(
          audioPath: audioPath,
          groqApiKey: groqKey,
          language: _audioLang,
        );
      }

      if (segments.isEmpty) {
        throw Exception('Tidak ada ucapan yang berhasil dikenali dari audio.');
      }

      final activeKey = _aiProvider == 'gemini' ? geminiKey : groqKey;
      final fallbackProvider = _aiProvider == 'gemini' ? 'groq' : 'gemini';
      final fallbackKey = _aiProvider == 'gemini' ? groqKey : geminiKey;
      if (_subtitleLang != 'original') {
        if (!mounted) return;
        setState(() {
          _progress = 0.68;
          _statusText = _subtitleLang == 'id'
              ? 'Menerjemahkan subtitle ke Bahasa Indonesia...'
              : 'Menerjemahkan subtitle ke English...';
        });
        segments = await AiClient.translateSegments(
          segments: segments,
          targetLanguage: _subtitleLang,
          provider: _aiProvider,
          apiKey: activeKey,
          fallbackProvider: fallbackProvider,
          fallbackApiKey: fallbackKey,
        );
      }

      if (!mounted) return;
      setState(() {
        _progress = 0.78;
        _statusText = 'Memilih momen viral 30–89 detik dengan AI...';
      });
      final moments = await AiClient.analyzeMoments(
        segments: segments,
        provider: _aiProvider,
        apiKey: activeKey,
        fallbackProvider: fallbackProvider,
        fallbackApiKey: fallbackKey,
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
          child: ExpansionTile(
            leading: const Icon(Icons.search),
            title: const Text('Cari Video YouTube (Gratis)'),
            subtitle: const Text('Cari video tanpa keluar aplikasi'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Contoh: podcast bisnis indonesia',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _searchYouTube(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _searching ? null : _searchYouTube,
                    child: Text(_searching ? '...' : 'Cari'),
                  ),
                ],
              ),
              if (_searchResults.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final item in _searchResults)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${item.author}${item.duration != null ? " • ${item.duration!.inMinutes}m" : ""}',
                    ),
                    trailing: const Icon(Icons.arrow_forward),
                    onTap: () {
                      setState(() {
                        _urlCtrl.text = item.watchUrl;
                        _searchResults = [];
                      });
                    },
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ai', label: Text('AI Auto'), icon: Icon(Icons.auto_awesome)),
                    ButtonSegment(value: 'manual', label: Text('Manual'), icon: Icon(Icons.content_cut)),
                    ButtonSegment(value: 'download', label: Text('Unduh'), icon: Icon(Icons.download)),
                  ],
                  selected: {_mode},
                  onSelectionChanged: _isRunning
                      ? null
                      : (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _urlCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Link Video (TikTok, IG, FB, Threads, YT)',
                    hintText: 'https://vt.tiktok.com/... atau IG / FB / Threads / YT',
                    helperText:
                        'Mendukung TikTok (tanpa watermark), IG Reels, FB Watch/Reels, Threads, & YouTube',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isRunning ? null : _pasteUrl,
                        icon: const Icon(Icons.content_paste, size: 18),
                        label: const Text('Paste Link'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_isRunning || _urlCtrl.text.isEmpty) ? null : _clearUrl,
                        icon: const Icon(Icons.clear, size: 18),
                        label: const Text('Clear'),
                      ),
                    ),
                  ],
                ),
                if (_mode == 'ai') ...[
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
                  DropdownButtonFormField<String>(
                    initialValue: _aiProvider,
                    decoration: const InputDecoration(
                      labelText: 'AI Otak (Gratis)',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'gemini', child: Text('Gemini 3.5 Flash (Free)')),
                      DropdownMenuItem(value: 'groq', child: Text('Groq GPT-OSS 120B (Free)')),
                    ],
                    onChanged: _isRunning
                        ? null
                        : (v) => setState(() => _aiProvider = v ?? 'gemini'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _audioLang,
                          decoration: const InputDecoration(
                            labelText: 'Bahasa Video',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'auto', child: Text('Auto', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'id', child: Text('Indonesia', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'en', child: Text('English', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: _isRunning
                              ? null
                              : (v) => setState(() => _audioLang = v ?? 'auto'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _subtitleLang,
                          decoration: const InputDecoration(
                            labelText: 'Bahasa Subtitle',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'id', child: Text('Indonesia', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'original', child: Text('Sesuai Video', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'en', child: Text('English', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: _isRunning
                              ? null
                              : (v) => setState(() => _subtitleLang = v ?? 'id'),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_mode == 'manual') ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualStartCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Mulai (detik)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _manualDurCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Durasi (detik)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _manualHeadlineCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Headline Atas (Opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _isRunning ? null : _pickManualSrt,
                    icon: const Icon(Icons.subtitles_outlined),
                    label: Text(_manualSrtName ?? 'Import Subtitle .SRT (Opsional)'),
                  ),
                ],
                if (_mode != 'download') ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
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
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _subtitlePreset,
                          decoration: const InputDecoration(
                            labelText: 'Gaya Subtitle',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'bold_pop', child: Text('Bold Pop')),
                            DropdownMenuItem(value: 'classic', child: Text('Klasik')),
                            DropdownMenuItem(value: 'minimal', child: Text('Minimal')),
                          ],
                          onChanged: _isRunning
                              ? null
                              : (v) => setState(() => _subtitlePreset = v ?? 'bold_pop'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isRunning ? null : _startFromUrl,
                        icon: Icon(
                          _mode == 'download' ? Icons.download : Icons.auto_awesome,
                        ),
                        label: Text(
                          _mode == 'download'
                              ? 'Unduh Video'
                              : _mode == 'manual'
                                  ? 'Potong URL'
                                  : 'Proses URL',
                        ),
                      ),
                    ),
                    if (_mode != 'download') ...[
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: _isRunning ? null : _pickLocalVideo,
                        icon: const Icon(Icons.video_file_outlined),
                        label: const Text('File Lokal'),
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
                Text('Status Pipeline', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                if (_progress != null) ...[
                  LinearProgressIndicator(value: _isRunning ? _progress : 1.0),
                  const SizedBox(height: 8),
                ],
                SelectableText(_statusText),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
