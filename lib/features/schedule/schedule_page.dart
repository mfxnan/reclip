import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/database/reclip_db.dart';
import '../../services/publisher/social_publisher.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  List<ScheduleRecord> _items = [];
  bool _loading = true;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final rows = await ReclipDb.instance.listSchedules();
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _publishItem(ScheduleRecord item) async {
    if (item.id == null) return;
    final clip = await ReclipDb.instance.getClip(item.clipId);
    if (clip == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Klip untuk jadwal ini sudah dihapus.')),
      );
      return;
    }

    setState(() => _publishing = true);
    try {
      final res = await SocialPublisher.publishClip(
        clip: clip,
        platform: item.platform,
      );
      await ReclipDb.instance.updateScheduleResult(
        id: item.id!,
        status: res.success ? 'published' : 'failed',
        publishedUrl: res.publishedUrl,
        errorMessage: res.success ? null : res.message,
      );
      await reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _runDueSchedules() async {
    final now = DateTime.now();
    final dueItems = _items.where((item) {
      if (item.status == 'published') return false;
      final dt = DateTime.tryParse(item.scheduledAtIso);
      return dt == null || !dt.isAfter(now);
    }).toList();

    if (dueItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada jadwal yang jatuh tempo.')),
      );
      return;
    }

    for (final item in dueItems) {
      await _publishItem(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Antrean jadwal masih kosong.\nPilih klip di tab Studio lalu tekan Jadwalkan.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _publishing ? null : _runDueSchedules,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Jalankan Antrean Jatuh Tempo'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: reload,
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final item = _items[index];
                return Card(
                  child: ListTile(
                    leading: Icon(
                      item.status == 'published'
                          ? Icons.check_circle
                          : item.status == 'failed'
                              ? Icons.error_outline
                              : Icons.schedule_send,
                      color: item.status == 'published'
                          ? Colors.green
                          : item.status == 'failed'
                              ? Colors.redAccent
                              : null,
                    ),
                    title: Text('${item.platform.toUpperCase()} • Klip #${item.clipId}'),
                    subtitle: Text(
                      [
                        'Jadwal: ${item.scheduledAtIso}',
                        'Status: ${item.status}',
                        if (item.errorMessage != null) 'Info: ${item.errorMessage}',
                      ].join('\n'),
                    ),
                    isThreeLine: true,
                    trailing: item.status != 'published'
                        ? FilledButton.tonal(
                            onPressed: _publishing ? null : () => _publishItem(item),
                            child: const Text('Publish'),
                          )
                        : item.publishedUrl != null
                            ? IconButton(
                                icon: const Icon(Icons.open_in_new),
                                onPressed: () => launchUrl(
                                  Uri.parse(item.publishedUrl!),
                                  mode: LaunchMode.externalApplication,
                                ),
                              )
                            : null,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
