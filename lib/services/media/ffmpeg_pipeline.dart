import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../ai/ai_client.dart';

class FfmpegPipeline {
  static const _visionChannel = MethodChannel('id.mfxnan.reclip/vision');

  /// Generates an ASS subtitle file with optional top headline banner.
  static String buildAssContent({
    required List<TranscriptSegment> segments,
    required double clipStartSec,
    required double clipEndSec,
    required String headline,
    String preset = 'bold_pop',
  }) {
    final fontSize = preset == 'minimal' ? 54 : 68;
    final primaryColour = preset == 'bold_pop' ? '&H0000FFFF' : '&H00FFFFFF';
    final outlineSize = preset == 'minimal' ? 3 : 5;

    final buffer = StringBuffer()
      ..writeln('[Script Info]')
      ..writeln('ScriptType: v4.00+')
      ..writeln('PlayResX: 1080')
      ..writeln('PlayResY: 1920')
      ..writeln('WrapStyle: 2')
      ..writeln()
      ..writeln('[V4+ Styles]')
      ..writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
      )
      ..writeln(
        'Style: Sub,Arial,$fontSize,$primaryColour,&H00FFFFFF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,$outlineSize,2,2,60,60,340,1',
      )
      ..writeln(
        'Style: Hook,Arial,62,&H00FFFFFF,&H00FFFFFF,&H00000000,&HB0000000,-1,0,0,0,100,100,0,0,3,16,0,8,60,60,210,1',
      )
      ..writeln()
      ..writeln('[Events]')
      ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
      );

    final clipDuration = (clipEndSec - clipStartSec).clamp(1.0, 600.0);
    if (headline.trim().isNotEmpty) {
      buffer.writeln(
        'Dialogue: 1,0:00:00.00,${_formatAssTime(clipDuration)},Hook,,0,0,0,,${_escapeAss(headline.toUpperCase())}',
      );
    }

    for (final seg in segments) {
      if (seg.endSec <= clipStartSec || seg.startSec >= clipEndSec) continue;
      final relStart = (seg.startSec - clipStartSec).clamp(0.0, clipDuration);
      final relEnd = (seg.endSec - clipStartSec).clamp(0.0, clipDuration);
      if (relEnd <= relStart) continue;
      buffer.writeln(
        'Dialogue: 0,${_formatAssTime(relStart)},${_formatAssTime(relEnd)},Sub,,0,0,0,,${_escapeAss(seg.text)}',
      );
    }
    return buffer.toString();
  }

  /// Builds FFmpeg filter_complex string for 1080x1920 vertical rendering.
  static String buildVerticalFilterGraph({
    required String framingMode,
    required String assPath,
    double faceCenterX = 0.5,
  }) {
    final escapedAss = assPath.replaceAll("'", r"\'").replaceAll(':', r'\:');
    final clampedX = faceCenterX.clamp(0.15, 0.85);

    if (framingMode == 'smart_crop') {
      return "crop=w='trunc(ih*9/16/2)*2':h='trunc(ih/2)*2':x='(iw-ow)*${clampedX.toStringAsFixed(3)}':y=0,"
          "scale=1080:1920:flags=lanczos,setsar=1,ass='$escapedAss'";
    }

    // Default: blur_bg 1080x1920 safe for podcasts, screen recordings, & gameplay
    return 'split=2[back][front];'
        '[back]scale=1080:1920:force_original_aspect_ratio=increase,'
        'crop=1080:1920,boxblur=20:2[bg];'
        '[front]scale=1080:1920:force_original_aspect_ratio=decrease[fg];'
        "[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1,ass='$escapedAss'";
  }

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

  static Future<String> extractMono16kAudio(String videoPath) async {
    final tmpDir = await getTemporaryDirectory();
    final outPath = p.join(
      tmpDir.path,
      'audio_${DateTime.now().millisecondsSinceEpoch}.flac',
    );
    final cmd = '-y -i "$videoPath" -vn -ac 1 -ar 16000 -c:a flac "$outPath"';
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

  static Future<({String title, String filePath})> downloadYouTubeVideo(
    String url, {
    void Function(double progress)? onProgress,
  }) async {
    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(url);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);
      final muxed = manifest.muxed.sortByVideoQuality();
      if (muxed.isEmpty) {
        throw Exception('Stream muxed tidak tersedia untuk video ini.');
      }
      final streamInfo = muxed.last;
      final stream = yt.videos.streamsClient.get(streamInfo);

      final appDir = await getApplicationDocumentsDirectory();
      final srcDir = Directory(p.join(appDir.path, 'sources'));
      if (!await srcDir.exists()) await srcDir.create(recursive: true);

      final filePath = p.join(srcDir.path, 'yt_${video.id.value}.mp4');
      final file = File(filePath);
      final sink = file.openWrite();

      final totalBytes = streamInfo.size.totalBytes;
      var downloaded = 0;
      await for (final chunk in stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        if (totalBytes > 0) {
          onProgress?.call((downloaded / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
      return (title: video.title, filePath: filePath);
    } finally {
      yt.close();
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
