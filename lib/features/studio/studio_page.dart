import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database/reclip_db.dart';
import '../../services/media/ffmpeg_pipeline.dart';
import 'clip_preview_sheet.dart';

class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  List<ClipRecord> _clips = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final items = await ReclipDb.instance.listClips();
      if (!mounted) return;
      setState(() {
        _clips = items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openPreview(ClipRecord clip) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ClipPreviewPage(clip: clip),
      ),
    );
    await reload();
  }

  Future<void> _saveToGallery(ClipRecord clip) async {
    final path = clip.renderedPath;
    if (path == null || path.isEmpty) return;
    try {
      final saved = await FfmpegPipeline.saveToGallery(path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Platform.isWindows || Platform.isLinux || Platform.isMacOS
                ? 'Video disimpan ke: $saved'
                : 'Video disimpan ke Galeri (Movies/Reclip)!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal simpan video: $e')),
      );
    }
  }

  Future<void> _shareClip(ClipRecord clip) async {
    final fullCaption = '${clip.headline}\n\n${clip.caption}\n\n${clip.hashtags}'.trim();
    await Clipboard.setData(ClipboardData(text: fullCaption));

    if (clip.renderedPath != null && clip.renderedPath!.isNotEmpty) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(clip.renderedPath!)],
          text: fullCaption,
        ),
      );
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Caption disalin ke clipboard (file belum dirender).')),
      );
    }
  }

  Future<void> _scheduleClip(ClipRecord clip) async {
    if (clip.id == null) return;
    final platform = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Jadwalkan ke Platform'),
        children: [
          for (final p in ['tiktok', 'youtube', 'instagram', 'facebook'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p),
              child: Text(p.toUpperCase()),
            ),
        ],
      ),
    );
    if (platform == null || !mounted) return;

    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted) return;

    final scheduled = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    await ReclipDb.instance.insertSchedule(
      ScheduleRecord(
        clipId: clip.id!,
        platform: platform,
        scheduledAtIso: scheduled.toIso8601String(),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Klip dijadwalkan ke $platform (${scheduled.toLocal()}).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_clips.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Belum ada klip.\nProses video dari tab Beranda untuk membuat klip 9:16 otomatis.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _clips.length,
        itemBuilder: (context, index) {
          final clip = _clips[index];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              onTap: () => _openPreview(clip),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Chip(
                          label: Text('Viral ${clip.viralScore}/100'),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 8),
                        Chip(
                          label: Text('${clip.durationSec.round()}s • ${clip.framingMode}'),
                          visualDensity: VisualDensity.compact,
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (clip.id != null) {
                              await ReclipDb.instance.deleteClip(clip.id!);
                              await reload();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      clip.headline,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(clip.caption),
                    const SizedBox(height: 4),
                    Text(
                      clip.hashtags,
                      style: TextStyle(color: Theme.of(context).colorScheme.primary),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _openPreview(clip),
                          icon: const Icon(Icons.play_circle_outline),
                          label: const Text('Preview & Edit'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => _saveToGallery(clip),
                          icon: const Icon(Icons.save_alt),
                          label: const Text('Galeri'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _shareClip(clip),
                          icon: const Icon(Icons.share),
                          label: const Text('Share'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _scheduleClip(clip),
                          icon: const Icon(Icons.schedule),
                          label: const Text('Jadwalkan'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
