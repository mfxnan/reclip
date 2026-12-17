import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../ai/ai_client.dart';

class ModelDownloadProgress {
  final String fileName;
  final int fileIndex;
  final int totalFiles;
  final double fileProgress;

  const ModelDownloadProgress({
    required this.fileName,
    required this.fileIndex,
    required this.totalFiles,
    required this.fileProgress,
  });

  double get overallProgress =>
      ((fileIndex + fileProgress) / totalFiles).clamp(0.0, 1.0);
}

class OfflineModelManager {
  static const _files = <({String name, String url})>[
    (
      name: 'tiny-encoder.int8.onnx',
      url:
          'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main/tiny-encoder.int8.onnx',
    ),
    (
      name: 'tiny-decoder.int8.onnx',
      url:
          'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main/tiny-decoder.int8.onnx',
    ),
    (
      name: 'tiny-tokens.txt',
      url:
          'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main/tiny-tokens.txt',
    ),
    (
      name: 'silero_vad.onnx',
      url:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
    ),
  ];

  static Future<Directory> getModelsDir() async {
    final doc = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(doc.path, 'models', 'whisper-tiny'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<bool> isModelReady() async {
    final dir = await getModelsDir();
    for (final f in _files) {
      final file = File(p.join(dir.path, f.name));
      if (!await file.exists() || await file.length() == 0) {
        return false;
      }
    }
    return true;
  }

  static Future<int> getTotalModelBytes() async {
    final dir = await getModelsDir();
    var total = 0;
    for (final f in _files) {
      final file = File(p.join(dir.path, f.name));
      if (await file.exists()) total += await file.length();
    }
    return total;
  }

  static Future<void> downloadModels({
    required void Function(ModelDownloadProgress progress) onProgress,
  }) async {
    final dir = await getModelsDir();
    final client = http.Client();
    try {
      for (var i = 0; i < _files.length; i++) {
        final item = _files[i];
        final targetFile = File(p.join(dir.path, item.name));
        if (await targetFile.exists() && await targetFile.length() > 0) {
          onProgress(
            ModelDownloadProgress(
              fileName: item.name,
              fileIndex: i,
              totalFiles: _files.length,
              fileProgress: 1.0,
            ),
          );
          continue;
        }

        final partFile = File('${targetFile.path}.part');
        final req = http.Request('GET', Uri.parse(item.url));
        final resp = await client.send(req);
        if (resp.statusCode != 200) {
          throw HttpException('Gagal unduh ${item.name} (HTTP ${resp.statusCode})');
        }

        final total = resp.contentLength ?? 0;
        var received = 0;
        final sink = partFile.openWrite();
        try {
          await for (final chunk in resp.stream) {
            sink.add(chunk);
            received += chunk.length;
            onProgress(
              ModelDownloadProgress(
                fileName: item.name,
                fileIndex: i,
                totalFiles: _files.length,
                fileProgress: total > 0 ? (received / total).clamp(0.0, 1.0) : 0.5,
              ),
            );
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        await partFile.rename(targetFile.path);
      }
    } finally {
      client.close();
    }
  }

  static Future<void> deleteModels() async {
    final dir = await getModelsDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

class OfflineWhisperService {
  /// Runs Silero VAD + Whisper Tiny int8 offline transcription inside a background Isolate.
  static Future<List<TranscriptSegment>> transcribeWav({
    required String wavPath,
    String language = 'auto',
  }) async {
    final ready = await OfflineModelManager.isModelReady();
    if (!ready) {
      throw StateError(
        'Model Whisper offline belum diunduh. Unduh di tab Pengaturan terlebih dahulu.',
      );
    }

    final dir = await OfflineModelManager.getModelsDir();
    final encoderPath = p.join(dir.path, 'tiny-encoder.int8.onnx');
    final decoderPath = p.join(dir.path, 'tiny-decoder.int8.onnx');
    final tokensPath = p.join(dir.path, 'tiny-tokens.txt');
    final vadPath = p.join(dir.path, 'silero_vad.onnx');
    final whisperLang = language == 'auto' ? '' : language;

    final rawSegments = await Isolate.run(() {
      sherpa_onnx.initBindings();

      final wave = sherpa_onnx.readWave(wavPath);
      if (wave.samples.isEmpty || wave.sampleRate != 16000) {
        throw StateError('File WAV harus 16kHz mono (${wave.sampleRate}Hz ditemukan).');
      }

      final recognizer = sherpa_onnx.OfflineRecognizer(
        sherpa_onnx.OfflineRecognizerConfig(
          model: sherpa_onnx.OfflineModelConfig(
            whisper: sherpa_onnx.OfflineWhisperModelConfig(
              encoder: encoderPath,
              decoder: decoderPath,
              language: whisperLang,
              task: 'transcribe',
            ),
            tokens: tokensPath,
            modelType: 'whisper',
            numThreads: 2,
            debug: false,
          ),
        ),
      );

      final vad = sherpa_onnx.VoiceActivityDetector(
        config: sherpa_onnx.VadModelConfig(
          sileroVad: sherpa_onnx.SileroVadModelConfig(
            model: vadPath,
            threshold: 0.5,
            minSilenceDuration: 0.35,
            minSpeechDuration: 0.25,
            maxSpeechDuration: 15.0,
            windowSize: 512,
          ),
          sampleRate: 16000,
          numThreads: 1,
          debug: false,
        ),
        bufferSizeInSeconds: 60,
      );

      final out = <Map<String, Object>>[];
      try {
        const windowSize = 512;
        final totalSamples = wave.samples.length;
        for (var offset = 0; offset < totalSamples; offset += windowSize) {
          final end =
              (offset + windowSize < totalSamples) ? offset + windowSize : totalSamples;
          final chunk = Float32List.sublistView(wave.samples, offset, end);
          if (chunk.length < windowSize) {
            final padded = Float32List(windowSize);
            padded.setAll(0, chunk);
            vad.acceptWaveform(padded);
          } else {
            vad.acceptWaveform(chunk);
          }

          while (!vad.isEmpty()) {
            final seg = vad.front();
            vad.pop();
            final text = _decodeSamples(recognizer, seg.samples, 16000);
            if (text.isNotEmpty) {
              final startSec = seg.start / 16000.0;
              final endSec = startSec + (seg.samples.length / 16000.0);
              out.add({'start': startSec, 'end': endSec, 'text': text});
            }
          }
        }

        vad.flush();
        while (!vad.isEmpty()) {
          final seg = vad.front();
          vad.pop();
          final text = _decodeSamples(recognizer, seg.samples, 16000);
          if (text.isNotEmpty) {
            final startSec = seg.start / 16000.0;
            final endSec = startSec + (seg.samples.length / 16000.0);
            out.add({'start': startSec, 'end': endSec, 'text': text});
          }
        }
      } finally {
        vad.free();
        recognizer.free();
      }
      return out;
    });

    return rawSegments
        .map(
          (m) => TranscriptSegment(
            startSec: (m['start'] as num).toDouble(),
            endSec: (m['end'] as num).toDouble(),
            text: m['text'] as String,
          ),
        )
        .toList();
  }

  static String _decodeSamples(
    sherpa_onnx.OfflineRecognizer recognizer,
    Float32List samples,
    int sampleRate,
  ) {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }
}
