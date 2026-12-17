import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

class ReleaseInfo {
  final String versionName;
  final int? versionCode;
  final String releaseNotes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final String? apkSha256;
  final String? ipaDownloadUrl;
  final String? windowsSetupUrl;
  final String? windowsPortableUrl;
  final String publishedAt;

  const ReleaseInfo({
    required this.versionName,
    this.versionCode,
    required this.releaseNotes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkSha256,
    this.ipaDownloadUrl,
    this.windowsSetupUrl,
    this.windowsPortableUrl,
    required this.publishedAt,
  });

  bool isNewerThan(String currentVersion, int currentBuildNumber) {
    if (versionCode != null && versionCode! > 0) {
      return versionCode! > currentBuildNumber;
    }
    return compareSemver(versionName, currentVersion) > 0;
  }

  static int compareSemver(String a, String b) {
    final pa = a.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('.');
    final pb = b.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('.');
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < pa.length ? int.tryParse(pa[i]) ?? 0 : 0;
      final vb = i < pb.length ? int.tryParse(pb[i]) ?? 0 : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}

class OtaUpdater {
  static const _channel = MethodChannel('id.mfxnan.reclip/ota');

  static Future<PackageInfo> getInstalledPackageInfo() => PackageInfo.fromPlatform();

  static Future<ReleaseInfo?> fetchLatestRelease({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient.get(
        Uri.parse(AppConfig.githubLatestReleaseApi),
        headers: {'Accept': 'application/vnd.github+json'},
      );
      if (resp.statusCode != 200) return null;

      final jsonMap = jsonDecode(resp.body) as Map<String, dynamic>;
      final tagName = (jsonMap['tag_name'] as String? ?? '0.0.0')
          .replaceFirst(RegExp(r'^[vV]'), '');
      final body = jsonMap['body'] as String? ?? 'Pembaruan tersedia.';
      final htmlUrl = jsonMap['html_url'] as String? ?? AppConfig.githubReleasesWebUrl;
      final publishedAt = jsonMap['published_at'] as String? ?? '';
      final assets = (jsonMap['assets'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();

      String? apkUrl;
      String? ipaUrl;
      String? windowsExeUrl;
      String? windowsZipUrl;
      String? versionJsonUrl;

      for (final asset in assets) {
        final name = (asset['name'] as String? ?? '').toLowerCase();
        final url = asset['browser_download_url'] as String?;
        if (url == null) continue;
        if (name.endsWith('.apk')) {
          apkUrl = url;
        } else if (name.endsWith('.ipa')) {
          ipaUrl = url;
        } else if (name.endsWith('.exe')) {
          windowsExeUrl = url;
        } else if (name.contains('windows') && name.endsWith('.zip')) {
          windowsZipUrl = url;
        } else if (name == 'version.json') {
          versionJsonUrl = url;
        }
      }

      int? remoteVersionCode;
      String? remoteSha256;
      String remoteNotes = body;

      if (versionJsonUrl != null) {
        try {
          final vResp = await httpClient.get(Uri.parse(versionJsonUrl));
          if (vResp.statusCode == 200) {
            final vMap = jsonDecode(vResp.body) as Map<String, dynamic>;
            remoteVersionCode = (vMap['versionCode'] as num?)?.toInt();
            remoteSha256 = vMap['apkSha256'] as String?;
            final notesFromJson = vMap['releaseNotes'] as String?;
            if (notesFromJson != null && notesFromJson.trim().isNotEmpty) {
              remoteNotes = notesFromJson;
            }
          }
        } catch (_) {
          // Fallback safely to GitHub Release body
        }
      }

      return ReleaseInfo(
        versionName: tagName,
        versionCode: remoteVersionCode,
        releaseNotes: remoteNotes,
        htmlUrl: htmlUrl,
        apkDownloadUrl: apkUrl,
        apkSha256: remoteSha256,
        ipaDownloadUrl: ipaUrl,
        windowsSetupUrl: windowsExeUrl,
        windowsPortableUrl: windowsZipUrl,
        publishedAt: publishedAt,
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<bool> canInstallAndroidPackages() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
  }

  static Future<void> openInstallPermissionSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod('openInstallSettings');
  }

  /// Downloads APK into cache/updates/ and verifies SHA-256 if provided,
  /// then launches Android PackageInstaller to overwrite in-place without uninstalling.
  static Future<void> downloadAndInstallAndroidApk(
    ReleaseInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    final url = release.apkDownloadUrl;
    if (url == null || url.isEmpty) {
      throw Exception('Asset APK tidak ditemukan di release ini.');
    }

    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final apkPath = p.join(updatesDir.path, 'reclip-${release.versionName}.apk');
    final apkFile = File(apkPath);

    final req = http.Request('GET', Uri.parse(url));
    final streamed = await req.send();
    if (streamed.statusCode != 200) {
      throw Exception('Gagal mengunduh APK (HTTP ${streamed.statusCode}).');
    }

    final total = streamed.contentLength ?? 0;
    var received = 0;
    final sink = apkFile.openWrite();
    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (release.apkSha256 != null && release.apkSha256!.isNotEmpty) {
      final bytes = await apkFile.readAsBytes();
      final actualHash = sha256.convert(bytes).toString().toLowerCase();
      if (actualHash != release.apkSha256!.toLowerCase()) {
        await apkFile.delete();
        throw Exception('Verifikasi SHA-256 gagal! File APK rusak atau tidak valid.');
      }
    }

    await _channel.invokeMethod('installApk', {'path': apkPath});
  }
}
