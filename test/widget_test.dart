import 'package:flutter_test/flutter_test.dart';
import 'package:reclip/core/database/reclip_db.dart';
import 'package:reclip/core/updater/ota_updater.dart';
import 'package:reclip/main.dart';
import 'package:reclip/services/ai/ai_client.dart';
import 'package:reclip/services/media/ffmpeg_pipeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('AiClient filters valid 30-89s viral moments from JSON', () {
    const raw = '''
    ```json
    [
      {"start_sec": 0, "end_sec": 15, "viral_score": 90, "headline": "Too short"},
      {"start_sec": 20, "end_sec": 65, "viral_score": 88, "headline": "Hook Bagus", "caption": "Cek ini", "hashtags": "#podcast"}
    ]
    ```
    ''';
    final moments = AiClient.parseAndValidateMoments(raw);
    expect(moments.length, 1);
    expect(moments.first.headline, 'Hook Bagus');
    expect(moments.first.durationSec, 45);
  });

  test('ClipRecord encodes and decodes transcript segments', () {
    final jsonStr = ClipRecord.encodeSegments(const [
      TranscriptSegment(startSec: 1.5, endSec: 4.0, text: 'Tes offline'),
    ]);
    final clip = ClipRecord(
      sourceTitle: 'Demo',
      sourcePath: '/tmp/a.mp4',
      startSec: 0,
      endSec: 35,
      viralScore: 80,
      headline: 'Judul',
      caption: 'Cap',
      hashtags: '#tag',
      segmentsJson: jsonStr,
      createdAt: '2026-12-16',
    );
    final decoded = clip.decodeSegments();
    expect(decoded.length, 1);
    expect(decoded.first.text, 'Tes offline');
  });

  test('FfmpegPipeline builds wrapped ASS subtitle and 9:16 filtergraph', () {
    final ass = FfmpegPipeline.buildAssContent(
      segments: const [
        TranscriptSegment(
          startSec: 10.0,
          endSec: 18.0,
          text: 'Setelah tiga belas tahun menunggu akhirnya game legendaris ini rilis juga untuk semua gamer',
        ),
      ],
      clipStartSec: 10.0,
      clipEndSec: 45.0,
      headline: '13 TAHUN MENUNGGU GTA 6 AKHIRNYA RILIS RESMI',
      preset: 'bold_pop',
    );
    expect(ass, contains('PlayResX: 1080'));
    expect(ass, contains('WrapStyle: 0'));
    expect(ass, contains(r'13 TAHUN MENUNGGU GTA 6\N'));
    expect(ass, contains(r'Setelah tiga belas tahun\Nmenunggu akhirnya'));
    expect(ass, contains('semua gamer'));

    final blurVf = FfmpegPipeline.buildVerticalFilterGraph(
      framingMode: 'blur_bg',
      assPath: '/tmp/sub.ass',
    );
    expect(blurVf, contains('boxblur=20:2'));

    final cropVf = FfmpegPipeline.buildVerticalFilterGraph(
      framingMode: 'smart_crop',
      assPath: '/tmp/sub.ass',
      fontsDir: '/tmp/fonts',
      faceCenterX: 0.7,
    );
    expect(cropVf, contains('0.700'));
    expect(cropVf, contains("fontsdir='/tmp/fonts'"));
  });

  test('AiClient parses standard SRT subtitles for manual mode', () {
    const srt = '''
1
00:00:01,500 --> 00:00:04,000
Baris pertama

2
00:00:05,000 --> 00:00:08,250
Baris kedua
''';
    final segs = AiClient.parseSrt(srt);
    expect(segs.length, 2);
    expect(segs[0].startSec, 1.5);
    expect(segs[0].text, 'Baris pertama');
    expect(segs[1].endSec, 8.25);
  });

  test('FfmpegPipeline parses YouTube search JSON safely for Streamed and LIVE items', () {
    const mockJson = '''
    {
      "contents": {
        "twoColumnSearchResultsRenderer": {
          "primaryContents": {
            "sectionListRenderer": {
              "contents": [
                {
                  "itemSectionRenderer": {
                    "contents": [
                      {
                        "videoRenderer": {
                          "videoId": "vid1",
                          "title": {"runs": [{"text": "Mabar Horror"}]},
                          "ownerText": {"runs": [{"text": "Windah Basudara"}]},
                          "publishedTimeText": {"simpleText": "Streamed 2 days ago"},
                          "viewCountText": {"simpleText": "1.2M views"},
                          "lengthText": {"simpleText": "1:40:08"}
                        }
                      },
                      {
                        "videoRenderer": {
                          "videoId": "vid2",
                          "title": {"simpleText": "LIVE STREAMING"},
                          "longBylineText": {"runs": [{"text": "Windah"}]},
                          "lengthText": {"simpleText": "LIVE"}
                        }
                      },
                      {
                        "videoRenderer": {
                          "videoId": "vid3",
                          "title": {"simpleText": "Clip Pendek"},
                          "shortBylineText": {"simpleText": "Creator"},
                          "lengthText": {"simpleText": "13.32"}
                        }
                      }
                    ]
                  }
                }
              ]
            }
          }
        }
      }
    }
    ''';
    final items = FfmpegPipeline.parseYouTubeSearchJson(mockJson);
    expect(items.length, 3);
    expect(items[0].id, 'vid1');
    expect(items[0].author, 'Windah Basudara');
    expect(items[0].duration, const Duration(hours: 1, minutes: 40, seconds: 8));
    expect(items[1].id, 'vid2');
    expect(items[1].duration, isNull);
    expect(items[2].id, 'vid3');
    expect(items[2].duration, const Duration(minutes: 13, seconds: 32));
  });

  test('ReleaseInfo detects newer versionCode and semver', () {
    const r = ReleaseInfo(
      versionName: '0.2.0',
      versionCode: 105,
      releaseNotes: 'Fitur baru',
      htmlUrl: 'https://github.com/mfxnan/reclip/releases',
      publishedAt: '2026-12-16T00:00:00Z',
    );
    expect(r.isNewerThan('0.1.0', 100), isTrue);
    expect(r.isNewerThan('0.2.0', 105), isFalse);
    expect(ReleaseInfo.compareSemver('0.10.0', '0.2.0'), greaterThan(0));
  });

  testWidgets('ReclipApp renders 4 navigation tabs', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ReclipApp());
    await tester.pump();
    expect(find.text('Reclip Studio'), findsOneWidget);
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('Jadwal'), findsOneWidget);
    expect(find.text('Pengaturan'), findsOneWidget);
  });
}
