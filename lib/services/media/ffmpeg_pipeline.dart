import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../ai/ai_client.dart';

class YouTubeSearchItem {
  final String id;
  final String title;
  final String author;
  final Duration? duration;

  const YouTubeSearchItem({
    required this.id,
    required this.title,
    required this.author,
    this.duration,
  });

  String get watchUrl => 'https://www.youtube.com/watch?v=$id';
}

class FfmpegPipeline {
  static const _visionChannel = MethodChannel('id.mfxnan.reclip/vision');
  static const _ytdlpChannel = MethodChannel('id.mfxnan.reclip/ytdlp');
  static const _mediaChannel = MethodChannel('id.mfxnan.reclip/media');

  /// Extracts bundled Roboto-Bold.ttf to appDocuments/fonts/ so libass works on Android & iOS.
  static Future<String> ensureBundledFontsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final fontsDir = Directory(p.join(appDir.path, 'fonts'));
    if (!await fontsDir.exists()) await fontsDir.create(recursive: true);

    final fontFile = File(p.join(fontsDir.path, 'Roboto-Bold.ttf'));
    if (!await fontFile.exists() || await fontFile.length() == 0) {
      final data = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      await fontFile.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    }
    return fontsDir.path;
  }

  /// Generates an ASS subtitle file with word-wrapped headline banner and short readable subtitle chunks.
  static String buildAssContent({
    required List<TranscriptSegment> segments,
    required double clipStartSec,
    required double clipEndSec,
    required String headline,
    String preset = 'bold_pop',
  }) {
    final fontSize = preset == 'minimal' ? 46 : 54;
    final primaryColour = preset == 'bold_pop' ? '&H0000FFFF' : '&H00FFFFFF';
    final outlineSize = preset == 'minimal' ? 3 : 4;

    final buffer = StringBuffer()
      ..writeln('[Script Info]')
      ..writeln('ScriptType: v4.00+')
      ..writeln('PlayResX: 1080')
      ..writeln('PlayResY: 1920')
      ..writeln('WrapStyle: 0')
      ..writeln()
      ..writeln('[V4+ Styles]')
      ..writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
      )
      ..writeln(
        'Style: Sub,Roboto,$fontSize,$primaryColour,&H00FFFFFF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,$outlineSize,2,2,80,80,320,1',
      )
      ..writeln(
        'Style: Hook,Roboto,48,&H00FFFFFF,&H00FFFFFF,&H00000000,&HB0000000,-1,0,0,0,100,100,0,0,3,14,0,8,80,80,190,1',
      )
      ..writeln()
      ..writeln('[Events]')
      ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
      );

    final clipDuration = (clipEndSec - clipStartSec).clamp(1.0, 600.0);
    if (headline.trim().isNotEmpty) {
      final wrappedHeadline = _wrapAssLines(headline.trim().toUpperCase(), maxChars: 24);
      buffer.writeln(
        'Dialogue: 1,0:00:00.00,${_formatAssTime(clipDuration)},Hook,,0,0,0,,${_escapeAss(wrappedHeadline)}',
      );
    }

    for (final seg in segments) {
      if (seg.endSec <= clipStartSec || seg.startSec >= clipEndSec) continue;
      final relStart = (seg.startSec - clipStartSec).clamp(0.0, clipDuration);
      final relEnd = (seg.endSec - clipStartSec).clamp(0.0, clipDuration);
      if (relEnd <= relStart) continue;

      final chunks = _splitIntoTimedChunks(
        text: seg.text,
        startSec: relStart,
        endSec: relEnd,
        maxWordsPerChunk: 6,
      );

      for (final chunk in chunks) {
        final wrapped = _wrapAssLines(chunk.text, maxChars: 26);
        buffer.writeln(
          'Dialogue: 0,${_formatAssTime(chunk.startSec)},${_formatAssTime(chunk.endSec)},Sub,,0,0,0,,${_escapeAss(wrapped)}',
        );
      }
    }
    return buffer.toString();
  }

  static List<TranscriptSegment> _splitIntoTimedChunks({
    required String text,
    required double startSec,
    required double endSec,
    int maxWordsPerChunk = 6,
  }) {
    final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length <= maxWordsPerChunk) {
      return [TranscriptSegment(startSec: startSec, endSec: endSec, text: words.join(' '))];
    }

    final totalDuration = endSec - startSec;
    final totalChars = words.fold<int>(0, (sum, w) => sum + w.length).clamp(1, 100000);
    final result = <TranscriptSegment>[];
    var cursorSec = startSec;

    for (var i = 0; i < words.length; i += maxWordsPerChunk) {
      final slice = words.sublist(
        i,
        (i + maxWordsPerChunk < words.length) ? i + maxWordsPerChunk : words.length,
      );
      final sliceChars = slice.fold<int>(0, (sum, w) => sum + w.length);
      final isLast = i + maxWordsPerChunk >= words.length;
      final nextSec = isLast ? endSec : cursorSec + totalDuration * (sliceChars / totalChars);
      if (nextSec > cursorSec) {
        result.add(
          TranscriptSegment(
            startSec: cursorSec,
            endSec: nextSec,
            text: slice.join(' '),
          ),
        );
      }
      cursorSec = nextSec;
    }
    return result;
  }

  static String _wrapAssLines(String text, {int maxChars = 26}) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return '';
    final lines = <String>[];
    var current = StringBuffer();
    for (final word in words) {
      if (current.isEmpty) {
        current.write(word);
      } else if (current.length + 1 + word.length <= maxChars) {
        current.write(' $word');
      } else {
        lines.add(current.toString());
        current = StringBuffer(word);
      }
    }
    if (current.isNotEmpty) lines.add(current.toString());
    return lines.join('\n');
  }

  /// Builds FFmpeg filter_complex string for 1080x1920 vertical rendering.
  static String buildVerticalFilterGraph({
    required String framingMode,
    required String assPath,
    String? fontsDir,
    double faceCenterX = 0.5,
  }) {
    final escapedAss = _escapeFilterPath(assPath);
    final fontsArg = (fontsDir != null && fontsDir.isNotEmpty)
        ? ":fontsdir='${_escapeFilterPath(fontsDir)}'"
        : '';
    final assFilter = "ass='$escapedAss'$fontsArg";
    final clampedX = faceCenterX.clamp(0.15, 0.85);

    if (framingMode == 'smart_crop') {
      return "crop=w='trunc(ih*9/16/2)*2':h='trunc(ih/2)*2':x='(iw-ow)*${clampedX.toStringAsFixed(3)}':y=0,"
          'scale=1080:1920:flags=lanczos,setsar=1,$assFilter';
    }

    return 'split=2[back][front];'
        '[back]scale=1080:1920:force_original_aspect_ratio=increase,'
        'crop=1080:1920,boxblur=20:2[bg];'
        '[front]scale=1080:1920:force_original_aspect_ratio=decrease[fg];'
        '[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1,$assFilter';
  }

  static String _escapeFilterPath(String raw) =>
      raw.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(':', r'\:');

  static Future<double> detectFaceCenterXForTimestamp({
    required String videoPath,
    required double timestampSec,
  }) async {
    final tmpDir = await getTemporaryDirectory();
    final framePath = p.join(tmpDir.path, 'face_probe_${timestampSec.round()}.jpg');
    final cmd =
        '-y -ss ${timestampSec.toStringAsFixed(2)} -i "$videoPath" -frames:v 1 -q:v 3 "$framePath"';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) return 0.5;

    try {
      final x = await _visionChannel.invokeMethod<double>(
        'detectFaceCenterX',
        {'path': framePath},
      );
      return x ?? 0.5;
    } finally {
      final f = File(framePath);
      if (await f.exists()) await f.delete();
    }
  }

  /// Extracts compact mono 16kHz AAC (~14 MB/hour) so Groq Whisper stays under its 25 MB limit.
  static Future<String> extractMono16kAudio(String videoPath) async {
    final tmpDir = await getTemporaryDirectory();
    final outPath = p.join(
      tmpDir.path,
      'audio_${DateTime.now().millisecondsSinceEpoch}.m4a',
    );
    final cmd = '-y -i "$videoPath" -vn -ac 1 -ar 16000 -c:a aac -b:a 32k "$outPath"';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      final logs = await session.getOutput();
      throw Exception('Gagal ekstrak audio: $logs');
    }
    return outPath;
  }

  static Future<String> extractMono16kWav(String videoPath) async {
    final tmpDir = await getTemporaryDirectory();
    final outPath = p.join(
      tmpDir.path,
      'audio_${DateTime.now().millisecondsSinceEpoch}.wav',
    );
    final cmd =
        '-y -i "$videoPath" -vn -ac 1 -ar 16000 -c:a pcm_s16le -f wav "$outPath"';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      final logs = await session.getOutput();
      throw Exception('Gagal ekstrak WAV 16kHz: $logs');
    }
    return outPath;
  }

  static Future<String> renderClip({
    required String sourcePath,
    required double startSec,
    required double endSec,
    required String framingMode,
    required String subtitlePreset,
    required String headline,
    required List<TranscriptSegment> segments,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final outDir = Directory(p.join(appDir.path, 'clips'));
    if (!await outDir.exists()) await outDir.create(recursive: true);

    final fontsDir = await ensureBundledFontsDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final assPath = p.join(outDir.path, 'sub_$stamp.ass');
    final outPath = p.join(outDir.path, 'reclip_$stamp.mp4');

    final assContent = buildAssContent(
      segments: segments,
      clipStartSec: startSec,
      clipEndSec: endSec,
      headline: headline,
      preset: subtitlePreset,
    );
    await File(assPath).writeAsString(assContent);

    var faceX = 0.5;
    if (framingMode == 'smart_crop') {
      faceX = await detectFaceCenterXForTimestamp(
        videoPath: sourcePath,
        timestampSec: (startSec + endSec) / 2.0,
      );
    }

    final vf = buildVerticalFilterGraph(
      framingMode: framingMode,
      assPath: assPath,
      fontsDir: fontsDir,
      faceCenterX: faceX,
    );

    final duration = (endSec - startSec).toStringAsFixed(2);
    final cmd = '-y -ss ${startSec.toStringAsFixed(2)} -t $duration -i "$sourcePath" '
        '-vf "$vf" -c:v libx264 -preset veryfast -crf 21 '
        '-c:a aac -b:a 128k -movflags +faststart "$outPath"';

    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      final logs = await session.getOutput();
      throw Exception('Render FFmpeg gagal: $logs');
    }
    return outPath;
  }

  static Future<String> saveToGallery(String videoPath) async {
    final res = await _mediaChannel.invokeMethod<String>(
      'saveToGallery',
      {'path': videoPath},
    );
    return res ?? 'saved';
  }

  static Future<String> updateAndroidYtDlp() async {
    if (kIsWeb || !Platform.isAndroid) {
      return 'Hanya tersedia di Android';
    }
    final status = await _ytdlpChannel.invokeMethod<String>('updateYtDlp');
    return status ?? 'DONE';
  }

  static Future<List<YouTubeSearchItem>> searchYouTube(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    const userAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

    Exception? lastError;

    // 1. Primary: YouTube InnerTube search endpoint (tahan video "Streamed ..." & LIVE)
    try {
      final resp = await http
          .post(
            Uri.parse('https://www.youtube.com/youtubei/v1/search?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': userAgent,
              'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': '2.20241201.00.00',
                  'hl': 'id',
                  'gl': 'ID',
                },
              },
              'query': trimmed,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 200) {
        final items = parseYouTubeSearchJson(resp.body);
        if (items.isNotEmpty) return items;
      } else {
        lastError = Exception('HTTP ${resp.statusCode} dari YouTube search API');
      }
    } catch (e) {
      lastError = Exception('Gagal menghubungi YouTube search API: $e');
    }

    // 2. Fallback: scrape ytInitialData JSON dari halaman hasil YouTube
    try {
      final resp = await http
          .get(
            Uri.parse(
              'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent(trimmed)}',
            ),
            headers: const {
              'User-Agent': userAgent,
              'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 200) {
        final initialJson = _extractYtInitialDataJson(resp.body);
        if (initialJson != null) {
          return parseYouTubeSearchJson(initialJson);
        }
      }
    } catch (e) {
      lastError = Exception('Fallback pencarian YouTube gagal: $e');
    }

    if (lastError != null) {
      throw lastError;
    }
    return [];
  }

  static List<YouTubeSearchItem> parseYouTubeSearchJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    final results = <YouTubeSearchItem>[];
    final seenIds = <String>{};

    void walk(dynamic node) {
      if (results.length >= 10) return;
      if (node is Map) {
        final vr = node['videoRenderer'];
        if (vr is Map) {
          final id = vr['videoId']?.toString().trim() ?? '';
          if (id.isNotEmpty && seenIds.add(id)) {
            final title = _readYtRunsText(vr['title']);
            final author = _readYtRunsText(
              vr['ownerText'] ?? vr['longBylineText'] ?? vr['shortBylineText'],
            );
            final lengthText = _readYtRunsText(vr['lengthText']);
            results.add(
              YouTubeSearchItem(
                id: id,
                title: title.isEmpty ? 'Video YouTube ($id)' : title,
                author: author.isEmpty ? 'YouTube' : author,
                duration: parseYouTubeDuration(lengthText),
              ),
            );
          }
        }
        for (final value in node.values) {
          if (results.length >= 10) break;
          walk(value);
        }
      } else if (node is List) {
        for (final item in node) {
          if (results.length >= 10) break;
          walk(item);
        }
      }
    }

    walk(decoded);
    return results;
  }

  static Duration? parseYouTubeDuration(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    final separator = cleaned.contains(':') ? ':' : '.';
    final parts = cleaned.split(separator);
    if (parts.length < 2 || parts.length > 3) return null;

    final nums = <int>[];
    for (final part in parts) {
      final parsed = int.tryParse(part.trim());
      if (parsed == null || parsed < 0) return null;
      nums.add(parsed);
    }

    if (nums.length == 2) {
      return Duration(minutes: nums[0], seconds: nums[1]);
    }
    return Duration(hours: nums[0], minutes: nums[1], seconds: nums[2]);
  }

  static String _readYtRunsText(dynamic obj) {
    if (obj is String) return obj.trim();
    if (obj is Map) {
      final simple = obj['simpleText'];
      if (simple is String && simple.trim().isNotEmpty) {
        return simple.trim();
      }
      final runs = obj['runs'];
      if (runs is List) {
        return runs
            .whereType<Map>()
            .map((r) => r['text']?.toString() ?? '')
            .join()
            .trim();
      }
    }
    return '';
  }

  static String? _extractYtInitialDataJson(String html) {
    const marker = 'var ytInitialData = ';
    final startIdx = html.indexOf(marker);
    if (startIdx == -1) return null;
    final jsonStart = startIdx + marker.length;
    final endIdx = html.indexOf(';</script>', jsonStart);
    if (endIdx == -1) return null;
    return html.substring(jsonStart, endIdx);
  }

  static Future<String> _fetchYouTubeTitleSafe(String videoId) async {
    try {
      final resp = await http
          .get(
            Uri.parse(
              'https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=$videoId&format=json',
            ),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final title = data['title'] as String?;
        if (title != null && title.trim().isNotEmpty) return title.trim();
      }
    } catch (_) {}
    return 'YouTube_$videoId';
  }

  /// Downloads YouTube video reliably:
  /// 1. On Android, uses bundled yt-dlp (youtubedl-android) first.
  /// 2. Falls back to multi-client youtube_explode_dart (requireWatchPage: false) + FFmpeg muxing.
  static Future<({String title, String filePath})> downloadYouTubeVideo(
    String url, {
    void Function(double progress)? onProgress,
  }) async {
    final videoId = VideoId.fromString(url.trim());
    final title = await _fetchYouTubeTitleSafe(videoId.value);
    final appDir = await getApplicationDocumentsDirectory();
    final srcDir = Directory(p.join(appDir.path, 'sources'));
    if (!await srcDir.exists()) await srcDir.create(recursive: true);

    String? ytdlpError;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        onProgress?.call(0.15);
        final res = await _ytdlpChannel.invokeMapMethod<String, dynamic>(
          'download',
          {'url': 'https://www.youtube.com/watch?v=${videoId.value}', 'outDir': srcDir.path},
        );
        final path = res?['filePath'] as String?;
        if (path != null && await File(path).exists()) {
          onProgress?.call(1.0);
          return (title: title, filePath: path);
        }
      } catch (e) {
        ytdlpError = e.toString();
      }
    }

    // Fallback (and primary on iOS): Multi-client YoutubeExplode without WatchPage scraping
    final yt = YoutubeExplode();
    try {
      final clients = [
        YoutubeApiClient.androidVr,
        YoutubeApiClient.androidSdkless,
        YoutubeApiClient.android,
        YoutubeApiClient.ios,
      ];

      Object? lastErr;
      for (final client in clients) {
        try {
          final manifest = await yt.videos.streamsClient.getManifest(
            videoId,
            ytClients: [client],
            requireWatchPage: false,
          );

          if (manifest.muxed.isNotEmpty) {
            final streamInfo = manifest.muxed.withHighestBitrate();
            final outPath = p.join(srcDir.path, 'yt_${videoId.value}.mp4');
            await _writeStreamToFile(
              yt.videos.streamsClient.get(streamInfo),
              outPath,
              streamInfo.size.totalBytes,
              onProgress,
            );
            return (title: title, filePath: outPath);
          }

          if (manifest.videoOnly.isNotEmpty && manifest.audioOnly.isNotEmpty) {
            final mp4Videos = manifest.videoOnly
                .where((v) => v.container == StreamContainer.mp4)
                .toList();
            final videoInfo = (mp4Videos.isNotEmpty ? mp4Videos : manifest.videoOnly)
                .withHighestBitrate();
            final m4aAudios = manifest.audioOnly
                .where((a) => a.container == StreamContainer.mp4)
                .toList();
            final audioInfo = (m4aAudios.isNotEmpty ? m4aAudios : manifest.audioOnly)
                .withHighestBitrate();

            final vPath = p.join(srcDir.path, 'tmp_v_${videoId.value}.${videoInfo.container.name}');
            final aPath = p.join(srcDir.path, 'tmp_a_${videoId.value}.${audioInfo.container.name}');
            final outPath = p.join(srcDir.path, 'yt_${videoId.value}.mp4');

            await _writeStreamToFile(
              yt.videos.streamsClient.get(videoInfo),
              vPath,
              videoInfo.size.totalBytes,
              (p0) => onProgress?.call(p0 * 0.7),
            );
            await _writeStreamToFile(
              yt.videos.streamsClient.get(audioInfo),
              aPath,
              audioInfo.size.totalBytes,
              (p0) => onProgress?.call(0.7 + p0 * 0.25),
            );

            final session = await FFmpegKit.execute(
              '-y -i "$vPath" -i "$aPath" -c copy -movflags +faststart "$outPath"',
            );
            final rc = await session.getReturnCode();
            if (await File(vPath).exists()) await File(vPath).delete();
            if (await File(aPath).exists()) await File(aPath).delete();
            if (ReturnCode.isSuccess(rc) && await File(outPath).exists()) {
              onProgress?.call(1.0);
              return (title: title, filePath: outPath);
            }
          }
        } catch (e) {
          lastErr = e;
        }
      }

      throw Exception(
        'Gagal mengunduh YouTube ($title). '
        '${ytdlpError != null ? "yt-dlp: $ytdlpError | " : ""}'
        'Fallback: $lastErr',
      );
    } finally {
      yt.close();
    }
  }

  static Future<void> _writeStreamToFile(
    Stream<List<int>> stream,
    String filePath,
    int totalBytes,
    void Function(double progress)? onProgress,
  ) async {
    final file = File(filePath);
    final sink = file.openWrite();
    var downloaded = 0;
    try {
      await for (final chunk in stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        if (totalBytes > 0) {
          onProgress?.call((downloaded / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  static String _formatAssTime(double seconds) {
    final totalCs = (seconds * 100).round();
    final h = totalCs ~/ 360000;
    final m = (totalCs % 360000) ~/ 6000;
    final s = (totalCs % 6000) ~/ 100;
    final cs = totalCs % 100;
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
  }

  static String _escapeAss(String text) =>
      text.replaceAll('\n', r'\N').replaceAll('{', '(').replaceAll('}', ')');
}
