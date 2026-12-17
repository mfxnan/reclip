import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../services/ai/ai_client.dart';

class ClipRecord {
  final int? id;
  final String sourceTitle;
  final String sourcePath;
  final double startSec;
  final double endSec;
  final int viralScore;
  final String headline;
  final String caption;
  final String hashtags;
  final String framingMode; // 'blur_bg' | 'smart_crop'
  final String subtitlePreset; // 'bold_pop' | 'classic' | 'minimal'
  final String segmentsJson;
  final String? renderedPath;
  final String status; // 'draft' | 'rendered' | 'scheduled' | 'published'
  final String createdAt;

  const ClipRecord({
    this.id,
    required this.sourceTitle,
    required this.sourcePath,
    required this.startSec,
    required this.endSec,
    required this.viralScore,
    required this.headline,
    required this.caption,
    required this.hashtags,
    this.framingMode = 'blur_bg',
    this.subtitlePreset = 'bold_pop',
    this.segmentsJson = '[]',
    this.renderedPath,
    this.status = 'draft',
    required this.createdAt,
  });

  double get durationSec => endSec - startSec;

  List<TranscriptSegment> decodeSegments() {
    try {
      final raw = jsonDecode(segmentsJson) as List<dynamic>;
      return raw
          .cast<Map<String, dynamic>>()
          .map(
            (m) => TranscriptSegment(
              startSec: (m['start_sec'] as num?)?.toDouble() ?? 0,
              endSec: (m['end_sec'] as num?)?.toDouble() ?? 0,
              text: m['text'] as String? ?? '',
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String encodeSegments(List<TranscriptSegment> segments) => jsonEncode(
        segments
            .map((s) => {'start_sec': s.startSec, 'end_sec': s.endSec, 'text': s.text})
            .toList(),
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'source_title': sourceTitle,
        'source_path': sourcePath,
        'start_sec': startSec,
        'end_sec': endSec,
        'viral_score': viralScore,
        'headline': headline,
        'caption': caption,
        'hashtags': hashtags,
        'framing_mode': framingMode,
        'subtitle_preset': subtitlePreset,
        'segments_json': segmentsJson,
        'rendered_path': renderedPath,
        'status': status,
        'created_at': createdAt,
      };

  factory ClipRecord.fromMap(Map<String, Object?> map) => ClipRecord(
        id: map['id'] as int?,
        sourceTitle: map['source_title'] as String? ?? 'Untitled',
        sourcePath: map['source_path'] as String? ?? '',
        startSec: (map['start_sec'] as num?)?.toDouble() ?? 0,
        endSec: (map['end_sec'] as num?)?.toDouble() ?? 30,
        viralScore: (map['viral_score'] as num?)?.toInt() ?? 0,
        headline: map['headline'] as String? ?? '',
        caption: map['caption'] as String? ?? '',
        hashtags: map['hashtags'] as String? ?? '',
        framingMode: map['framing_mode'] as String? ?? 'blur_bg',
        subtitlePreset: map['subtitle_preset'] as String? ?? 'bold_pop',
        segmentsJson: map['segments_json'] as String? ?? '[]',
        renderedPath: map['rendered_path'] as String?,
        status: map['status'] as String? ?? 'draft',
        createdAt: map['created_at'] as String? ?? '',
      );

  ClipRecord copyWith({
    int? id,
    String? framingMode,
    String? subtitlePreset,
    String? segmentsJson,
    String? renderedPath,
    String? status,
    String? headline,
    String? caption,
    String? hashtags,
  }) =>
      ClipRecord(
        id: id ?? this.id,
        sourceTitle: sourceTitle,
        sourcePath: sourcePath,
        startSec: startSec,
        endSec: endSec,
        viralScore: viralScore,
        headline: headline ?? this.headline,
        caption: caption ?? this.caption,
        hashtags: hashtags ?? this.hashtags,
        framingMode: framingMode ?? this.framingMode,
        subtitlePreset: subtitlePreset ?? this.subtitlePreset,
        segmentsJson: segmentsJson ?? this.segmentsJson,
        renderedPath: renderedPath ?? this.renderedPath,
        status: status ?? this.status,
        createdAt: createdAt,
      );
}

class ScheduleRecord {
  final int? id;
  final int clipId;
  final String platform; // 'youtube' | 'tiktok' | 'instagram' | 'facebook'
  final String scheduledAtIso;
  final String status; // 'queued' | 'published' | 'failed'
  final String? publishedUrl;
  final String? errorMessage;

  const ScheduleRecord({
    this.id,
    required this.clipId,
    required this.platform,
    required this.scheduledAtIso,
    this.status = 'queued',
    this.publishedUrl,
    this.errorMessage,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'clip_id': clipId,
        'platform': platform,
        'scheduled_at': scheduledAtIso,
        'status': status,
        'published_url': publishedUrl,
        'error_message': errorMessage,
      };

  factory ScheduleRecord.fromMap(Map<String, Object?> map) => ScheduleRecord(
        id: map['id'] as int?,
        clipId: (map['clip_id'] as num).toInt(),
        platform: map['platform'] as String? ?? 'tiktok',
        scheduledAtIso: map['scheduled_at'] as String? ?? '',
        status: map['status'] as String? ?? 'queued',
        publishedUrl: map['published_url'] as String?,
        errorMessage: map['error_message'] as String?,
      );
}

class ReclipDb {
  ReclipDb._();
  static final ReclipDb instance = ReclipDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    String dbPath;
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final supportDir = await getApplicationSupportDirectory();
      if (!await supportDir.exists()) await supportDir.create(recursive: true);
      dbPath = supportDir.path;
    } else {
      dbPath = await getDatabasesPath();
    }
    final fullPath = p.join(dbPath, 'reclip.db');
    _db = await openDatabase(
      fullPath,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE clips (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            source_title TEXT NOT NULL,
            source_path TEXT NOT NULL,
            start_sec REAL NOT NULL,
            end_sec REAL NOT NULL,
            viral_score INTEGER NOT NULL,
            headline TEXT NOT NULL,
            caption TEXT NOT NULL,
            hashtags TEXT NOT NULL,
            framing_mode TEXT NOT NULL,
            subtitle_preset TEXT NOT NULL,
            segments_json TEXT NOT NULL DEFAULT '[]',
            rendered_path TEXT,
            status TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE schedules (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            clip_id INTEGER NOT NULL,
            platform TEXT NOT NULL,
            scheduled_at TEXT NOT NULL,
            status TEXT NOT NULL,
            published_url TEXT,
            error_message TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE clips ADD COLUMN segments_json TEXT NOT NULL DEFAULT '[]'",
          );
          await db.execute('ALTER TABLE schedules ADD COLUMN published_url TEXT');
          await db.execute('ALTER TABLE schedules ADD COLUMN error_message TEXT');
        }
      },
    );
    return _db!;
  }

  Future<int> insertClip(ClipRecord clip) async {
    final db = await database;
    return db.insert('clips', clip.toMap());
  }

  Future<ClipRecord?> getClip(int id) async {
    final db = await database;
    final rows = await db.query('clips', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return ClipRecord.fromMap(rows.first);
  }

  Future<List<ClipRecord>> listClips() async {
    final db = await database;
    final rows = await db.query('clips', orderBy: 'id DESC');
    return rows.map(ClipRecord.fromMap).toList();
  }

  Future<void> updateClip(ClipRecord clip) async {
    if (clip.id == null) return;
    final db = await database;
    await db.update('clips', clip.toMap(), where: 'id = ?', whereArgs: [clip.id]);
  }

  Future<void> deleteClip(int id) async {
    final db = await database;
    await db.delete('clips', where: 'id = ?', whereArgs: [id]);
    await db.delete('schedules', where: 'clip_id = ?', whereArgs: [id]);
  }

  Future<int> insertSchedule(ScheduleRecord item) async {
    final db = await database;
    return db.insert('schedules', item.toMap());
  }

  Future<List<ScheduleRecord>> listSchedules() async {
    final db = await database;
    final rows = await db.query('schedules', orderBy: 'scheduled_at ASC');
    return rows.map(ScheduleRecord.fromMap).toList();
  }

  Future<void> updateScheduleResult({
    required int id,
    required String status,
    String? publishedUrl,
    String? errorMessage,
  }) async {
    final db = await database;
    await db.update(
      'schedules',
      {
        'status': status,
        'published_url': publishedUrl,
        'error_message': errorMessage,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
