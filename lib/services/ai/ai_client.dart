import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';

class TranscriptSegment {
  final double startSec;
  final double endSec;
  final String text;

  const TranscriptSegment({
    required this.startSec,
    required this.endSec,
    required this.text,
  });

  String toPromptLine() =>
      '[${startSec.toStringAsFixed(1)}s-${endSec.toStringAsFixed(1)}s] $text';
}

class ViralMomentProposal {
  final double startSec;
  final double endSec;
  final int viralScore;
  final String headline;
  final String caption;
  final String hashtags;

  const ViralMomentProposal({
    required this.startSec,
    required this.endSec,
    required this.viralScore,
    required this.headline,
    required this.caption,
    required this.hashtags,
  });

  double get durationSec => endSec - startSec;
}

class AiClient {
  static Future<String> testGroqKey(String apiKey) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) throw Exception('Groq API Key masih kosong.');
    final resp = await http.get(
      Uri.parse('https://api.groq.com/openai/v1/models'),
      headers: {'Authorization': 'Bearer $cleanKey'},
    );
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final models = (data['data'] as List<dynamic>? ?? [])
          .map((m) => (m as Map<String, dynamic>)['id'] as String? ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
      final active = AppConfig.groqChatFallbackModels
          .firstWhere((m) => models.contains(m), orElse: () => models.firstOrNull ?? '-');
      return 'Groq API terhubung (OK • Model aktif: $active).';
    }
    throw HttpException('Groq gagal (HTTP ${resp.statusCode}): ${resp.body}');
  }

  static Future<String> testGeminiKey(String apiKey) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) throw Exception('Gemini API Key masih kosong.');
    Exception? lastErr;
    for (final model in AppConfig.geminiFallbackModels) {
      try {
        await _callGeminiModel(apiKey: cleanKey, model: model, prompt: 'Balas OK');
        return 'Gemini API terhubung (OK • Model aktif: $model).';
      } catch (e) {
        lastErr = e is Exception ? e : Exception(e.toString());
      }
    }
    throw lastErr ?? Exception('Gemini gagal terhubung.');
  }

  /// Parses standard .srt subtitle file for manual mode without AI.
  static List<TranscriptSegment> parseSrt(String content) {
    final blocks = content.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final out = <TranscriptSegment>[];
    final timePattern = RegExp(
      r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{3})',
    );

    for (final block in blocks) {
      final lines = block.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final match = timePattern.firstMatch(lines[i]);
        if (match == null) continue;
        final start = _srtToSec(match.group(1)!, match.group(2)!, match.group(3)!, match.group(4)!);
        final end = _srtToSec(match.group(5)!, match.group(6)!, match.group(7)!, match.group(8)!);
        final text = lines.sublist(i + 1).join(' ').trim();
        if (text.isNotEmpty && end > start) {
          out.add(TranscriptSegment(startSec: start, endSec: end, text: text));
        }
        break;
      }
    }
    return out;
  }

  static double _srtToSec(String h, String m, String s, String ms) =>
      int.parse(h) * 3600 +
      int.parse(m) * 60 +
      int.parse(s) +
      int.parse(ms) / 1000.0;

  /// Transcribes 16kHz audio using Groq Free Tier Whisper with automatic model fallback.
  /// Pass [language] = 'auto' to let Whisper detect the spoken language automatically.
  static Future<List<TranscriptSegment>> transcribeWithGroq({
    required String audioPath,
    required String groqApiKey,
    String language = 'auto',
  }) async {
    final fileSize = await File(audioPath).length();
    if (fileSize > 24 * 1024 * 1024) {
      throw Exception(
        'Ukuran audio (${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB) melebihi batas 25 MB Groq. Gunakan mode Whisper Offline.',
      );
    }

    Exception? lastErr;
    for (final model in AppConfig.groqWhisperFallbackModels) {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(AppConfig.groqWhisperUrl),
      )
        ..headers['Authorization'] = 'Bearer ${groqApiKey.trim()}'
        ..fields['model'] = model
        ..fields['response_format'] = 'verbose_json'
        ..files.add(await http.MultipartFile.fromPath('file', audioPath));

      if (language != 'auto' && language.trim().isNotEmpty) {
        request.fields['language'] = language.trim();
      }

      final streamed = await request.send();
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode == 200) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final rawSegments = (decoded['segments'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>();

        return rawSegments
            .map(
              (s) => TranscriptSegment(
                startSec: (s['start'] as num?)?.toDouble() ?? 0.0,
                endSec: (s['end'] as num?)?.toDouble() ?? 0.0,
                text: (s['text'] as String? ?? '').trim(),
              ),
            )
            .where((s) => s.text.isNotEmpty && s.endSec > s.startSec)
            .toList();
      }
      lastErr = HttpException('Groq Whisper ($model) HTTP ${streamed.statusCode}: $body');
      if (streamed.statusCode == 429 || streamed.statusCode == 503) {
        await Future<void>.delayed(const Duration(seconds: 3));
        continue;
      }
      if (streamed.statusCode != 404 && streamed.statusCode != 400) break;
    }
    throw lastErr ?? Exception('Groq Whisper gagal.');
  }

  /// Translates transcript segments to target language ('id' or 'en') while preserving timestamps.
  static Future<List<TranscriptSegment>> translateSegments({
    required List<TranscriptSegment> segments,
    required String targetLanguage,
    required String provider, // 'gemini' | 'groq'
    required String apiKey,
    String? fallbackProvider,
    String? fallbackApiKey,
  }) async {
    if (segments.isEmpty || targetLanguage == 'original') return segments;

    final langName = targetLanguage == 'id' ? 'Bahasa Indonesia alami' : 'natural English';
    final result = <TranscriptSegment>[];

    // Translate in batches of 35 segments with gentle pacing to avoid free-tier RPM limits
    for (var i = 0; i < segments.length; i += 35) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      final batch = segments.sublist(
        i,
        (i + 35 < segments.length) ? i + 35 : segments.length,
      );
      final numbered = [
        for (var j = 0; j < batch.length; j++) {'i': j, 't': batch[j].text},
      ];
      final prompt = '''
Terjemahkan teks subtitle berikut ke dalam $langName secara ringkas dan natural untuk video pendek.
Balas HANYA JSON array valid dengan format persis:
[{"i": 0, "t": "hasil terjemahan"}]

Data:
${jsonEncode(numbered)}
''';
      try {
        final raw = await _callAiWithFailover(
          provider: provider,
          apiKey: apiKey,
          prompt: prompt,
          fallbackProvider: fallbackProvider,
          fallbackApiKey: fallbackApiKey,
        );
        final cleaned = raw
            .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
            .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
            .trim();
        final sIdx = cleaned.indexOf('[');
        final eIdx = cleaned.lastIndexOf(']');
        if (sIdx == -1 || eIdx <= sIdx) {
          result.addAll(batch);
          continue;
        }
        final translatedList =
            (jsonDecode(cleaned.substring(sIdx, eIdx + 1)) as List<dynamic>)
                .cast<Map<String, dynamic>>();
        final map = <int, String>{
          for (final item in translatedList)
            if (item['i'] is num && item['t'] is String)
              (item['i'] as num).toInt(): (item['t'] as String).trim(),
        };
        for (var j = 0; j < batch.length; j++) {
          final seg = batch[j];
          final t = map[j];
          result.add(
            TranscriptSegment(
              startSec: seg.startSec,
              endSec: seg.endSec,
              text: (t != null && t.isNotEmpty) ? t : seg.text,
            ),
          );
        }
      } catch (_) {
        result.addAll(batch);
      }
    }
    return result;
  }

  /// Selects viral 30-89s clips with hook headlines & captions using Gemini or Groq with model & provider fallback.
  static Future<List<ViralMomentProposal>> analyzeMoments({
    required List<TranscriptSegment> segments,
    required String provider, // 'gemini' | 'groq'
    required String apiKey,
    String? fallbackProvider,
    String? fallbackApiKey,
    int maxClips = 3,
  }) async {
    if (segments.isEmpty) return [];

    var transcriptText = segments.map((s) => s.toPromptLine()).join('\n');
    if (provider == 'groq' && transcriptText.length > 24000) {
      transcriptText = transcriptText.substring(0, 24000);
    }

    final prompt = '''
Kamu adalah editor video pendek (TikTok / YouTube Shorts / Reels) profesional.
Dari transkrip bertimestamp di bawah, pilih maksimal $maxClips momen paling viral.
ATURAN WAJIB:
1. Durasi setiap klip HARUS antara 30 sampai 89 detik (end_sec - start_sec >= 30 dan <= 89).
2. Pastikan awal dan akhir klip membentuk kalimat/gagasan yang utuh.
3. Balas HANYA dengan JSON array valid tanpa markdown, format:
[{"start_sec": 12.0, "end_sec": 58.5, "viral_score": 88, "headline": "HOOK SINGKAT MAX 8 KATA", "caption": "Caption menarik 1-2 kalimat", "hashtags": "#podcast #edukasi #shorts"}]

Transkrip:
$transcriptText
''';

    final rawJsonText = await _callAiWithFailover(
      provider: provider,
      apiKey: apiKey,
      prompt: prompt,
      fallbackProvider: fallbackProvider,
      fallbackApiKey: fallbackApiKey,
    );

    return parseAndValidateMoments(rawJsonText);
  }

  static Future<String> _callAiWithFailover({
    required String provider,
    required String apiKey,
    required String prompt,
    String? fallbackProvider,
    String? fallbackApiKey,
  }) async {
    try {
      return provider == 'gemini'
          ? await _callGeminiWithFallback(apiKey: apiKey.trim(), prompt: prompt)
          : await _callGroqChatWithFallback(apiKey: apiKey.trim(), prompt: prompt);
    } catch (primaryErr) {
      final fbKey = fallbackApiKey?.trim() ?? '';
      if (fallbackProvider != null &&
          fallbackProvider != provider &&
          fbKey.isNotEmpty) {
        return fallbackProvider == 'gemini'
            ? await _callGeminiWithFallback(apiKey: fbKey, prompt: prompt)
            : await _callGroqChatWithFallback(apiKey: fbKey, prompt: prompt);
      }
      rethrow;
    }
  }

  static List<ViralMomentProposal> parseAndValidateMoments(String rawOutput) {
    final cleaned = rawOutput
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .trim();

    final startIdx = cleaned.indexOf('[');
    final endIdx = cleaned.lastIndexOf(']');
    if (startIdx == -1 || endIdx <= startIdx) return [];

    final list = jsonDecode(cleaned.substring(startIdx, endIdx + 1)) as List<dynamic>;
    final proposals = <ViralMomentProposal>[];

    for (final item in list.cast<Map<String, dynamic>>()) {
      final start = (item['start_sec'] as num?)?.toDouble() ?? 0;
      final end = (item['end_sec'] as num?)?.toDouble() ?? 0;
      final duration = end - start;
      if (duration < 28.0 || duration > 92.0) continue;

      proposals.add(
        ViralMomentProposal(
          startSec: start,
          endSec: end,
          viralScore: ((item['viral_score'] as num?)?.toInt() ?? 75).clamp(1, 100),
          headline: (item['headline'] as String? ?? 'Klip Pilihan').trim(),
          caption: (item['caption'] as String? ?? '').trim(),
          hashtags: (item['hashtags'] as String? ?? '#reclip #shorts').trim(),
        ),
      );
    }
    return proposals;
  }

  static Future<String> _callGeminiWithFallback({
    required String apiKey,
    required String prompt,
  }) async {
    Exception? lastErr;
    for (final model in AppConfig.geminiFallbackModels) {
      try {
        return await _callGeminiModel(apiKey: apiKey, model: model, prompt: prompt);
      } catch (e) {
        lastErr = e is Exception ? e : Exception(e.toString());
        if (e.toString().contains('HTTP 429')) {
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
      }
    }
    throw lastErr ?? Exception('Semua model Gemini gagal merespons.');
  }

  static Future<String> _callGeminiModel({
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    final uri = Uri.parse(
      '${AppConfig.geminiBaseUrl}/$model:generateContent?key=$apiKey',
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': prompt}
              ]
            }
          ],
          'generationConfig': {
            'temperature': 0.4,
            'responseMimeType': 'application/json',
          }
        }),
      );

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final candidates = data['candidates'] as List<dynamic>? ?? [];
        if (candidates.isEmpty) throw Exception('Gemini tidak mengembalikan respons.');
        final parts = (candidates.first['content']['parts'] as List<dynamic>?) ?? [];
        return parts.map((p) => p['text'] as String? ?? '').join();
      }
      if ((resp.statusCode == 429 || resp.statusCode == 503) && attempt == 0) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      throw HttpException('Gemini ($model) HTTP ${resp.statusCode}: ${resp.body}');
    }
    throw Exception('Gemini ($model) gagal.');
  }

  static Future<String> _callGroqChatWithFallback({
    required String apiKey,
    required String prompt,
  }) async {
    Exception? lastErr;
    for (final model in AppConfig.groqChatFallbackModels) {
      try {
        return await _callGroqChatModel(apiKey: apiKey, model: model, prompt: prompt);
      } catch (e) {
        lastErr = e is Exception ? e : Exception(e.toString());
        if (e.toString().contains('HTTP 429')) {
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
      }
    }
    throw lastErr ?? Exception('Semua model Groq gagal merespons.');
  }

  static Future<String> _callGroqChatModel({
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final resp = await http.post(
        Uri.parse(AppConfig.groqChatUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
        },
        body: jsonEncode({
          'model': model,
          'temperature': 0.4,
          'messages': [
            {'role': 'user', 'content': prompt}
          ],
        }),
      );

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final choices = data['choices'] as List<dynamic>? ?? [];
        if (choices.isEmpty) throw Exception('Groq tidak mengembalikan respons.');
        return choices.first['message']['content'] as String? ?? '';
      }
      if ((resp.statusCode == 429 || resp.statusCode == 503) && attempt == 0) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      throw HttpException('Groq ($model) HTTP ${resp.statusCode}: ${resp.body}');
    }
    throw Exception('Groq ($model) gagal.');
  }
}
