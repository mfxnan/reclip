import 'package:material_ui/material_ui.dart';

import '../../core/database/reclip_db.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  List<ScheduleRecord> _items = [];
  bool _loading = true;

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

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final item = _items[index];
          return Card(
            child: ListTile(
              leading: const Icon(Icons.event_available),
              title: Text('${item.platform.toUpperCase()} • Klip #${item.clipId}'),
              subtitle: Text('Jadwal: ${item.scheduledAtIso}\nStatus: ${item.status}'),
              isThreeLine: true,
              trailing: item.status == 'queued'
                  ? TextButton(
                      onPressed: () async {
                        if (item.id != null) {
                          await ReclipDb.instance.updateScheduleStatus(item.id!, 'published');
                          await reload();
                        }
                      },
                      child: const Text('Tandai Terbit'),
                    )
                  : const Icon(Icons.check_circle, color: Colors.green),
            ),
          );
        },
      ),
    );
  }
}
