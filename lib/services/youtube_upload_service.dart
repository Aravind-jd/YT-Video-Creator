import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// — YOUTUBE DATA API V3 UPLOAD SERVICE —
class YouTubeUploadResult {
  final String videoId;
  final String videoUrl;

  const YouTubeUploadResult({required this.videoId, required this.videoUrl});
}

class YouTubeUploadService {
  static const _uploadEndpoint =
      'https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status';

  // — RESUMABLE VIDEO UPLOAD (YOUTUBE DATA API V3) —
  Future<YouTubeUploadResult> uploadShort({
    required String accessToken,
    required String filePath,
    required String title,
    required String description,
    required List<String> tags,
    String privacyStatus = 'private',
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Direct MP4 upload requires a native Android/iOS/Desktop build where FFmpeg renders the .mp4 file.',
      );
    }

    final file = File(filePath);
    if (!file.existsSync()) {
      throw Exception('Generated video file not found at: $filePath');
    }

    final fileLength = await file.length();
    final token = accessToken.trim();
    if (token.isEmpty) {
      throw Exception('Please provide a valid YouTube OAuth 2.0 Access Token.');
    }

    // 1. Initiate resumable upload session with snippet & status metadata
    final initRes = await http.post(
      Uri.parse(_uploadEndpoint),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Length': '$fileLength',
        'X-Upload-Content-Type': 'video/mp4',
      },
      body: jsonEncode({
        'snippet': {
          'title': title.length > 100 ? title.substring(0, 100) : title,
          'description': description,
          'tags': tags,
          'categoryId': '22',
        },
        'status': {
          'privacyStatus': privacyStatus,
          'selfDeclaredMadeForKids': false,
        },
      }),
    );

    if (initRes.statusCode != 200 && initRes.statusCode != 201) {
      throw Exception(_extractApiError(initRes.body, initRes.statusCode));
    }

    final uploadUrl = initRes.headers['location'];
    if (uploadUrl == null || uploadUrl.isEmpty) {
      throw Exception('YouTube API did not return a resumable upload session URL.');
    }

    // 2. Upload MP4 bytes to the resumable session URL
    onProgress?.call(0.2);
    final bytes = await file.readAsBytes();
    onProgress?.call(0.5);

    final uploadRes = await http.put(
      Uri.parse(uploadUrl),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'video/mp4',
        'Content-Length': '$fileLength',
      },
      body: bytes,
    );

    onProgress?.call(1.0);

    if (uploadRes.statusCode != 200 && uploadRes.statusCode != 201) {
      throw Exception(_extractApiError(uploadRes.body, uploadRes.statusCode));
    }

    final decoded = jsonDecode(uploadRes.body) as Map<String, dynamic>;
    final videoId = decoded['id']?.toString() ?? '';
    if (videoId.isEmpty) {
      throw Exception('Upload succeeded but no YouTube video ID was returned.');
    }

    return YouTubeUploadResult(
      videoId: videoId,
      videoUrl: 'https://youtube.com/shorts/$videoId',
    );
  }

  String _extractApiError(String body, int statusCode) {
    try {
      final json = jsonDecode(body);
      final msg = json['error']?['message']?.toString();
      if (msg != null && msg.isNotEmpty) {
        return 'YouTube API ($statusCode): $msg';
      }
    } catch (_) {}
    return 'YouTube API error ($statusCode)';
  }
}
