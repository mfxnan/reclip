import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/database/reclip_db.dart';
import '../../services/media/ffmpeg_pipeline.dart';

class ClipPreviewPage extends StatefulWidget {
  final ClipRecord clip;

  const ClipPreviewPage({super.key, required this.clip});

  @override
  State<ClipPreviewPage> createState() => _ClipPreviewPageState();
}

class _ClipPreviewPageState extends State<ClipPreviewPage> {
  late ClipRecord _clip;
  late TextEditingController _headlineCtrl;
  late TextEditingController _captionCtrl;
  late TextEditingController _hashtagsCtrl;
  late String _framingMode;
  late String _subtitlePreset;

  VideoPlayerController? _controller;
  bool _rendering = false;

  @override
  void initState() {
    super.initState();
    _clip = widget.clip;
    _headlineCtrl = TextEditingController(text: _clip.headline);
    _captionCtrl = TextEditingController(text: _clip.caption);
    _hashtagsCtrl = TextEditingController(text: _clip.hashtags);
    _framingMode = _clip.framingMode;
    _subtitlePreset = _clip.subtitlePreset;
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final path = _clip.renderedPath;
    if (path == null || path.isEmpty || !await File(path).exists()) return;

    await _controller?.dispose();
    final ctrl = VideoPlayerController.file(File(path));
    await ctrl.initialize();
    await ctrl.setLooping(true);
    if (!mounted) {
      await ctrl.dispose();
      return;
    }
    setState(() => _controller = ctrl);
  }

  Future<void> _saveMetadataOnly() async {
    final updated = _clip.copyWith(
      headline: _headlineCtrl.text.trim(),
      caption: _captionCtrl.text.trim(),
      hashtags: _hashtagsCtrl.text.trim(),
      framingMode: _framingMode,
      subtitlePreset: _subtitlePreset,
    );
    await ReclipDb.instance.updateClip(updated);
    if (!mounted) return;
    setState(() => _clip = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Teks klip disimpan.')),
    );
  }

  Future<void> _reRenderClip() async {
    if (!await File(_clip.sourcePath).exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File video sumber sudah tidak ada di perangkat.')),
      );
      return;
    }

    setState(() => _rendering = true);
    try {
      await _controller?.pause();
      final segments = _clip.decodeSegments();
      final newHeadline = _headlineCtrl.text.trim();
      final outPath = await FfmpegPipeline.renderClip(
        sourcePath: _clip.sourcePath,
        startSec: _clip.startSec,
        endSec: _clip.endSec,
        framingMode: _framingMode,
        subtitlePreset: _subtitlePreset,
        headline: newHeadline,
        segments: segments,
      );

      final updated = _clip.copyWith(
        headline: newHeadline,
        caption: _captionCtrl.text.trim(),
        hashtags: _hashtagsCtrl.text.trim(),
        framingMode: _framingMode,
        subtitlePreset: _subtitlePreset,
        renderedPath: outPath,
        status: 'rendered',
      );
      await ReclipDb.instance.updateClip(updated);
      if (!mounted) return;
      setState(() => _clip = updated);
      await _initPlayer();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Render ulang selesai!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Render ulang gagal: $e')),
      );
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _headlineCtrl.dispose();
    _captionCtrl.dispose();
    _hashtagsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Preview & Edit Klip'),
        actions: [
          TextButton(
            onPressed: _rendering ? null : _saveMetadataOnly,
            child: const Text('Simpan Teks'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: ctrl != null && ctrl.value.isInitialized
                  ? AspectRatio(
                      aspectRatio: ctrl.value.aspectRatio,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          VideoPlayer(ctrl),
                          IconButton.filled(
                            iconSize: 36,
                            icon: Icon(
                              ctrl.value.isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            onPressed: () {
                              setState(() {
                                ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
                              });
                            },
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(
                      height: 360,
                      child: Center(child: Text('Preview video tidak tersedia')),
                    ),
            ),
          ),
          if (ctrl != null && ctrl.value.isInitialized) ...[
            const SizedBox(height: 8),
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: ctrl,
              builder: (context, value, _) {
                final maxMs = value.duration.inMilliseconds.toDouble().clamp(1.0, 1e9);
                final posMs = value.position.inMilliseconds.toDouble().clamp(0.0, maxMs);
                return Column(
                  children: [
                    Slider(
                      value: posMs,
                      max: maxMs,
                      onChanged: (v) => ctrl.seekTo(Duration(milliseconds: v.round())),
                    ),
                    Text(
                      '${value.position.inSeconds}s / ${value.duration.inSeconds}s',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _headlineCtrl,
            decoration: const InputDecoration(
              labelText: 'Headline / Hook Atas',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _captionCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Caption Sosmed',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _hashtagsCtrl,
            decoration: const InputDecoration(
              labelText: 'Hashtags',
              border: OutlineInputBorder(),
            ),
          ),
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
                  onChanged: _rendering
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
                  onChanged: _rendering
                      ? null
                      : (v) => setState(() => _subtitlePreset = v ?? 'bold_pop'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _rendering ? null : _reRenderClip,
            icon: _rendering
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.movie_filter),
            label: Text(_rendering ? 'Merender ulang...' : 'Simpan & Render Ulang Video'),
          ),
        ],
      ),
    );
  }
}
