import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/reclip_db.dart';

class PublishResult {
  final bool success;
  final String? publishedUrl;
  final String message;

  const PublishResult({
    required this.success,
    this.publishedUrl,
    required this.message,
  });
}

class SocialPublisher {
  static Future<PublishResult> publishClip({
    required ClipRecord clip,
    required String platform,
  }) async {
    final videoPath = clip.renderedPath;
    if (videoPath == null || videoPath.isEmpty || !await File(videoPath).exists()) {
      return const PublishResult(
        success: false,
        message: 'File video hasil render tidak ditemukan.',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    final fullText = '${clip.headline}\n\n${clip.caption}\n\n${clip.hashtags}'.trim();

    switch (platform) {
      case 'youtube':
        final ytToken = prefs.getString('yt_access_token')?.trim() ?? '';
        if (ytToken.isNotEmpty) {
          return _uploadToYouTubeShorts(
            videoFile: File(videoPath),
            accessToken: ytToken,
            title: clip.headline,
            description: fullText,
          );
        }
        break;
      case 'facebook':
        final fbPageId = prefs.getString('fb_page_id')?.trim() ?? '';
        final fbToken = prefs.getString('fb_page_token')?.trim() ?? '';
        if (fbPageId.isNotEmpty && fbToken.isNotEmpty) {
          return _uploadToFacebookReels(
            videoFile: File(videoPath),
            pageId: fbPageId,
            pageToken: fbToken,
            description: fullText,
          );
        }
        break;
      case 'instagram':
        final igUserId = prefs.getString('ig_user_id')?.trim() ?? '';
        final igToken = prefs.getString('ig_access_token')?.trim() ?? '';
        if (igUserId.isNotEmpty && igToken.isNotEmpty) {
          return _uploadToInstagramReels(
            videoFile: File(videoPath),
            igUserId: igUserId,
            accessToken: igToken,
            caption: fullText,
          );
        }
        break;
      case 'tiktok':
        final ttToken = prefs.getString('tt_access_token')?.trim() ?? '';
        if (ttToken.isNotEmpty) {
          return _uploadToTikTokInbox(
            videoFile: File(videoPath),
            accessToken: ttToken,
          );
        }
        break;
    }

    // Free fallback: Native Share Sheet + clipboard auto-copy
    await Clipboard.setData(ClipboardData(text: fullText));
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(videoPath)],
        text: fullText,
      ),
    );
    return PublishResult(
      success: true,
      message: 'Token API $platform belum diisi — dibuka lewat Share Sheet (caption disalin).',
    );
  }

  /// YouTube Data API v3 Resumable Upload (100% Free).
  static Future<PublishResult> _uploadToYouTubeShorts({
    required File videoFile,
    required String accessToken,
    required String title,
    required String description,
  }) async {
    final bytes = await videoFile.readAsBytes();
    final safeTitle = title.length > 90 ? title.substring(0, 90) : title;
    final initUri = Uri.parse(
      'https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status',
    );

    final initResp = await http.post(
      initUri,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Length': bytes.length.toString(),
        'X-Upload-Content-Type': 'video/mp4',
      },
      body: jsonEncode({
        'snippet': {
          'title': '$safeTitle #Shorts',
          'description': description,
          'categoryId': '22',
        },
        'status': {'privacyStatus': 'private'},
      }),
    );

    if (initResp.statusCode != 200 && initResp.statusCode != 201) {
      return PublishResult(
        success: false,
        message: 'YouTube init gagal (HTTP ${initResp.statusCode}): ${initResp.body}',
      );
    }

    final uploadUrl = initResp.headers['location'];
    if (uploadUrl == null || uploadUrl.isEmpty) {
      return const PublishResult(
        success: false,
        message: 'YouTube tidak mengembalikan Location upload URL.',
      );
    }

    final putResp = await http.put(
      Uri.parse(uploadUrl),
      headers: {
        'Content-Type': 'video/mp4',
        'Content-Length': bytes.length.toString(),
      },
      body: bytes,
    );

    if (putResp.statusCode != 200 && putResp.statusCode != 201) {
      return PublishResult(
        success: false,
        message: 'YouTube upload gagal (HTTP ${putResp.statusCode}): ${putResp.body}',
      );
    }

    final data = jsonDecode(putResp.body) as Map<String, dynamic>;
    final videoId = data['id'] as String?;
    return PublishResult(
      success: true,
      publishedUrl: videoId != null ? 'https://youtube.com/shorts/$videoId' : null,
      message: 'Berhasil diunggah ke YouTube Shorts (status: private).',
    );
  }

  /// Meta Graph API v26.0 Facebook Page Reels 3-Phase Upload (100% Free).
  static Future<PublishResult> _uploadToFacebookReels({
    required File videoFile,
    required String pageId,
    required String pageToken,
    required String description,
  }) async {
    final startResp = await http.post(
      Uri.parse('https://graph.facebook.com/v26.0/$pageId/video_reels'),
      body: {'upload_phase': 'start', 'access_token': pageToken},
    );
    if (startResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'FB Reels start gagal: ${startResp.body}',
      );
    }
    final startData = jsonDecode(startResp.body) as Map<String, dynamic>;
    final videoId = startData['video_id'] as String?;
    final uploadUrl = startData['upload_url'] as String?;
    if (videoId == null || uploadUrl == null) {
      return const PublishResult(success: false, message: 'FB Reels response tidak lengkap.');
    }

    final bytes = await videoFile.readAsBytes();
    final uploadResp = await http.post(
      Uri.parse(uploadUrl),
      headers: {
        'Authorization': 'OAuth $pageToken',
        'offset': '0',
        'file_size': bytes.length.toString(),
      },
      body: bytes,
    );
    if (uploadResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'FB Reels binary upload gagal: ${uploadResp.body}',
      );
    }

    final finishResp = await http.post(
      Uri.parse('https://graph.facebook.com/v26.0/$pageId/video_reels'),
      body: {
        'upload_phase': 'finish',
        'video_id': videoId,
        'video_state': 'PUBLISHED',
        'description': description,
        'access_token': pageToken,
      },
    );
    if (finishResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'FB Reels publish gagal: ${finishResp.body}',
      );
    }

    return PublishResult(
      success: true,
      publishedUrl: 'https://www.facebook.com/reel/$videoId',
      message: 'Berhasil dipublikasikan ke Facebook Reels.',
    );
  }

  /// Meta Graph API v26.0 Instagram Reels Resumable Upload (100% Free).
  static Future<PublishResult> _uploadToInstagramReels({
    required File videoFile,
    required String igUserId,
    required String accessToken,
    required String caption,
  }) async {
    final containerResp = await http.post(
      Uri.parse('https://graph.facebook.com/v26.0/$igUserId/media'),
      body: {
        'media_type': 'REELS',
        'upload_type': 'resumable',
        'caption': caption,
        'access_token': accessToken,
      },
    );
    if (containerResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'IG Reels container gagal: ${containerResp.body}',
      );
    }
    final containerData = jsonDecode(containerResp.body) as Map<String, dynamic>;
    final containerId = containerData['id'] as String?;
    final uploadUri = containerData['uri'] as String?;
    if (containerId == null || uploadUri == null) {
      return const PublishResult(success: false, message: 'IG container tidak valid.');
    }

    final bytes = await videoFile.readAsBytes();
    final upResp = await http.post(
      Uri.parse(uploadUri),
      headers: {
        'Authorization': 'OAuth $accessToken',
        'offset': '0',
        'file_size': bytes.length.toString(),
      },
      body: bytes,
    );
    if (upResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'IG upload binary gagal: ${upResp.body}',
      );
    }

    final pubResp = await http.post(
      Uri.parse('https://graph.facebook.com/v26.0/$igUserId/media_publish'),
      body: {'creation_id': containerId, 'access_token': accessToken},
    );
    if (pubResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'IG Reels publish gagal: ${pubResp.body}',
      );
    }

    final pubData = jsonDecode(pubResp.body) as Map<String, dynamic>;
    final mediaId = pubData['id'] as String?;
    return PublishResult(
      success: true,
      publishedUrl: mediaId != null ? 'https://www.instagram.com/reel/$mediaId' : null,
      message: 'Berhasil dipublikasikan ke Instagram Reels.',
    );
  }

  /// TikTok Content Posting API v2 Inbox/Draft Upload (100% Free).
  static Future<PublishResult> _uploadToTikTokInbox({
    required File videoFile,
    required String accessToken,
  }) async {
    final bytes = await videoFile.readAsBytes();
    final initResp = await http.post(
      Uri.parse('https://open.tiktokapis.com/v2/post/publish/inbox/video/init/'),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json; charset=UTF-8',
      },
      body: jsonEncode({
        'source_info': {
          'source': 'FILE_UPLOAD',
          'video_size': bytes.length,
          'chunk_size': bytes.length,
          'total_chunk_count': 1,
        }
      }),
    );

    if (initResp.statusCode != 200) {
      return PublishResult(
        success: false,
        message: 'TikTok init gagal (HTTP ${initResp.statusCode}): ${initResp.body}',
      );
    }

    final decoded = jsonDecode(initResp.body) as Map<String, dynamic>;
    final uploadUrl = decoded['data']?['upload_url'] as String?;
    if (uploadUrl == null || uploadUrl.isEmpty) {
      return const PublishResult(
        success: false,
        message: 'TikTok tidak mengembalikan upload_url.',
      );
    }

    final putResp = await http.put(
      Uri.parse(uploadUrl),
      headers: {
        'Content-Type': 'video/mp4',
        'Content-Range': 'bytes 0-${bytes.length - 1}/${bytes.length}',
      },
      body: bytes,
    );

    if (putResp.statusCode != 200 && putResp.statusCode != 201) {
      return PublishResult(
        success: false,
        message: 'TikTok upload gagal (HTTP ${putResp.statusCode}): ${putResp.body}',
      );
    }

    return const PublishResult(
      success: true,
      message: 'Video terkirim ke Draft/Inbox TikTok Anda!',
    );
  }
}
