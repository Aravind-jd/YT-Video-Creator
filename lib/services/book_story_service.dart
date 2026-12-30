import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../models/book_models.dart';

// — BOOK-TO-VIDEO AI SCRIPT, PEXELS CLIPS & FFMPEG ASSEMBLER —
class BookStoryService {
  // — GENERATE 20-25 MIN CHAPTER SCRIPT VIA GEMINI —
  Future<BookVideoPlan> generateBookScript({
    required String bookTitle,
    required String author,
    required String style,
    required int targetMinutes,
    required String geminiApiKey,
  }) async {
    final clampedMinutes = targetMinutes.clamp(20, 25);
    final totalSec = clampedMinutes * 60;
    final chapterCount = 10;
    final secPerChapter = (totalSec / chapterCount).round();
    final key = geminiApiKey.trim();

    if (key.isEmpty) {
      throw Exception('Please enter your Gemini API Key to generate the book story script.');
    }

    final authorClause = author.trim().isNotEmpty ? ' by ${author.trim()}' : '';
    final prompt = '''
You are an expert YouTube documentary storyteller.
Create a detailed $clampedMinutes-minute YouTube video script explaining the book "$bookTitle"$authorClause in "$style" style.
Split it into exactly $chapterCount engaging chapters (~$secPerChapter seconds each, totaling ~$totalSec seconds).
For each chapter, write rich, clear spoken narration (~300-380 words per chapter) and a concise 3-5 word Pexels stock-video search query.

Return ONLY valid JSON matching this schema (no markdown fences):
{
  "chapters": [
    {
      "chapterNumber": 1,
      "title": "Chapter title",
      "narration": "Full spoken narration...",
      "visualQuery": "person reading book library",
      "durationSec": $secPerChapter
    }
  ]
}
''';

    final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/interactions');

    final res = await http.post(
      uri,
      headers: {
        'x-goog-api-key': key,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'gemini-3.5-flash-lite',
        'input': [
          {
            'type': 'user_input',
            'content': [
              {'type': 'text', 'text': prompt}
            ],
          }
        ],
        'response_format': {
          'type': 'text',
          'mime_type': 'application/json',
        },
      }),
    );

    if (res.statusCode != 200) {
      throw Exception('Gemini API error (${res.statusCode}): ${res.body}');
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final steps = (decoded['steps'] as List?) ?? [];
    var rawText = '';
    for (final step in steps) {
      if (step is Map && step['type'] == 'model_output') {
        final content = (step['content'] as List?) ?? [];
        for (final item in content) {
          if (item is Map && item['type'] == 'text' && item['text'] != null) {
            rawText = item['text'].toString();
          }
        }
      }
    }
    if (rawText.isEmpty) {
      throw Exception('Gemini returned an empty script.');
    }

    final cleaned = rawText
        .replaceAll(RegExp(r'^```json\s*|\s*```$'), '')
        .trim();
    final jsonPlan = jsonDecode(cleaned) as Map<String, dynamic>;
    final rawChapters = (jsonPlan['chapters'] as List?) ?? [];

    if (rawChapters.isEmpty) {
      throw Exception('No chapters were generated for "$bookTitle".');
    }

    final chapters = <BookChapterScene>[];
    for (var i = 0; i < rawChapters.length; i++) {
      final c = rawChapters[i] as Map<String, dynamic>;
      chapters.add(BookChapterScene(
        chapterNumber: (c['chapterNumber'] as num?)?.toInt() ?? (i + 1),
        title: c['title']?.toString() ?? 'Chapter ${i + 1}',
        narration: c['narration']?.toString() ?? '',
        visualQuery: c['visualQuery']?.toString() ?? 'reading book aesthetic',
        durationSec: (c['durationSec'] as num?)?.toInt() ?? secPerChapter,
      ));
    }

    return BookVideoPlan(
      bookTitle: bookTitle.trim(),
      author: author.trim(),
      style: style,
      targetMinutes: clampedMinutes,
      chapters: chapters,
    );
  }

  // — FETCH STOCK CLIP (PEXELS IF KEY PROVIDED, ELSE ZERO-KEY FALLBACK) —
  Future<String> fetchPexelsClip({
    required String query,
    required String pexelsApiKey,
    required int chapterIndex,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Stock clip downloading and FFmpeg assembly require Android, iOS, or Desktop.');
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, 'book_sources'));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final outPath = p.join(
      dir.path,
      'scene_${chapterIndex}_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final key = pexelsApiKey.trim();
    if (key.isNotEmpty) {
      final uri = Uri.parse(
        'https://api.pexels.com/videos/search?query=${Uri.encodeComponent(query)}&orientation=landscape&per_page=3',
      );
      final res = await http.get(uri, headers: {'Authorization': key});
      if (res.statusCode != 200) {
        throw Exception('Pexels API error (${res.statusCode}): ${res.body}');
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final videos = (data['videos'] as List?) ?? [];
      if (videos.isNotEmpty) {
        final files = (videos.first['video_files'] as List?) ?? [];
        final hd = files.firstWhere(
          (f) => (f['quality'] == 'hd' || (f['width'] as num? ?? 0) >= 1280),
          orElse: () => files.first,
        );
        final downloadUrl = hd['link']?.toString() ?? '';
        if (downloadUrl.isNotEmpty) {
          final videoRes = await http.get(Uri.parse(downloadUrl));
          if (videoRes.statusCode == 200) {
            await File(outPath).writeAsBytes(videoRes.bodyBytes);
            return outPath;
          }
        }
      }
    }

    // Zero-key fallback: generate a sleek 5s 1280x720 dark-cinematic animated loop via FFmpeg
    final colors = ['0x0D1B2A', '0x1B1438', '0x1F1024', '0x0F2922', '0x241610'];
    final bg = colors[(chapterIndex - 1) % colors.length];
    final genCmd =
        '-y -f lavfi -i "color=c=$bg:s=1280x720:r=30:d=5,geq=lum=\'lum(X,Y)+12*sin(2*PI*T/5+X/180)\'" '
        '-c:v libx264 -preset ultrafast -pix_fmt yuv420p "$outPath"';
    final session = await FFmpegKit.execute(genCmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      throw Exception('Failed to generate fallback background clip for chapter $chapterIndex.');
    }
    return outPath;
  }

  // — SYNTHESIZE CHAPTER VOICEOVER (GEMINI 3.8 FLASH TTS) —
  Future<String?> generateChapterVoiceover({
    required String narration,
    required String geminiApiKey,
    required int chapterIndex,
  }) async {
    if (kIsWeb || narration.trim().isEmpty) return null;
    final key = geminiApiKey.trim();
    if (key.isEmpty) return null;

    final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/interactions');
    final res = await http.post(
      uri,
      headers: {
        'x-goog-api-key': key,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'gemini-3.8-flash-tts',
        'input': [
          {
            'type': 'user_input',
            'content': [
              {
                'type': 'text',
                'text': narration,
                'annotations': [
                  {
                    'type': 'speech_metadata',
                    'style': 'engaging documentary narrator',
                  }
                ],
              }
            ],
          }
        ],
        'response_format': {'type': 'audio'},
        'generation_config': {
          'speech_config': [
            {'voice': 'Kore'}
          ],
        },
      }),
    );

    if (res.statusCode != 200) {
      throw Exception('Gemini TTS error (${res.statusCode}): ${res.body}');
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final steps = (decoded['steps'] as List?) ?? [];
    String? base64Audio;
    for (final step in steps) {
      if (step is Map && step['type'] == 'model_output') {
        final content = (step['content'] as List?) ?? [];
        for (final item in content) {
          if (item is Map && item['type'] == 'audio' && item['data'] != null) {
            base64Audio = item['data'].toString();
          }
        }
      }
    }

    if (base64Audio == null || base64Audio.isEmpty) {
      throw Exception('Gemini TTS returned no audio data for chapter $chapterIndex.');
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, 'book_audio'));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final wavPath = p.join(
      dir.path,
      'voice_ch_${chapterIndex}_${DateTime.now().millisecondsSinceEpoch}.wav',
    );
    await File(wavPath).writeAsBytes(base64Decode(base64Audio));
    return wavPath;
  }

  // — ASSEMBLE 20-25 MIN 16:9 CHAPTER VIDEO WITH FFMPEG —
  Future<String> renderBookVideo({
    required BookVideoPlan plan,
    required List<BookChapterScene> scenesWithClips,
    required bool burnSubtitles,
    void Function(String status)? onStatus,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('FFmpeg long-form rendering runs on Android, iOS, and Desktop.');
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final workDir = Directory(p.join(docsDir.path, 'book_work_${DateTime.now().millisecondsSinceEpoch}'));
    final outDir = Directory(p.join(docsDir.path, 'generated_books'));
    workDir.createSync(recursive: true);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    final segmentPaths = <String>[];

    try {
      for (var i = 0; i < scenesWithClips.length; i++) {
        final scene = scenesWithClips[i];
        final clipPath = scene.localClipPath;
        if (clipPath == null || !File(clipPath).existsSync()) {
          throw Exception('Missing stock clip for Chapter ${scene.chapterNumber}');
        }

        onStatus?.call('Rendering Chapter ${i + 1}/${scenesWithClips.length}: ${scene.title}...');
        final segPath = p.join(workDir.path, 'seg_$i.mp4');
        final escTitle = scene.title
            .replaceAll("'", '')
            .replaceAll(':', ' -');

        final filter = burnSubtitles
            ? "[0:v]scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720,setsar=1,"
                "drawtext=text='Chapter ${scene.chapterNumber}\\: $escTitle':fontcolor=white:fontsize=34:"
                "box=1:boxcolor=black@0.55:boxborderw=10:x=(w-text_w)/2:y=h-90[v]"
            : '[0:v]scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720,setsar=1[v]';

        // Loop stock clip and mux real TTS voiceover audio (or silent fallback)
        final audioPath = scene.localAudioPath;
        final hasTts = audioPath != null && File(audioPath).existsSync();
        final cmd = hasTts
            ? '-y -stream_loop -1 -i "$clipPath" -i "$audioPath" '
                '-filter_complex "$filter" -map "[v]" -map 1:a -shortest '
                '-c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p -r 30 -c:a aac -b:a 128k "$segPath"'
            : '-y -stream_loop -1 -i "$clipPath" -f lavfi -i anullsrc=channel_layout=stereo:sample_rate=44100 '
                '-t ${scene.durationSec} -filter_complex "$filter" -map "[v]" -map 1:a '
                '-c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p -r 30 -c:a aac -b:a 128k "$segPath"';

        final session = await FFmpegKit.execute(cmd);
        final rc = await session.getReturnCode();
        if (!ReturnCode.isSuccess(rc)) {
          final logs = await session.getAllLogsAsString();
          throw Exception('FFmpeg chapter render failed: ${logs?.split('\n').last ?? 'Unknown error'}');
        }
        segmentPaths.add(segPath);
      }

      onStatus?.call('Concatenating ${plan.targetMinutes}-minute book video...');
      final concatFile = File(p.join(workDir.path, 'concat.txt'));
      concatFile.writeAsStringSync(
        segmentPaths.map((s) => "file '${s.replaceAll("'", "'\\''")}'").join('\n'),
      );

      final safeName = plan.bookTitle
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      final outPath = p.join(
        outDir.path,
        '${safeName.isEmpty ? 'book_video' : safeName}_${plan.targetMinutes}m.mp4',
      );

      final mergeCmd = '-y -f concat -safe 0 -i "${concatFile.path}" -c copy -movflags +faststart "$outPath"';
      final mergeSession = await FFmpegKit.execute(mergeCmd);
      final mergeRc = await mergeSession.getReturnCode();
      if (!ReturnCode.isSuccess(mergeRc)) {
        final logs = await mergeSession.getAllLogsAsString();
        throw Exception('FFmpeg concat failed: ${logs?.split('\n').last ?? 'Unknown error'}');
      }

      return outPath;
    } finally {
      if (workDir.existsSync()) {
        workDir.deleteSync(recursive: true);
      }
    }
  }

  // — BUILD CHAPTER TIMESTAMPS DESCRIPTION FOR YOUTUBE —
  String buildChapterDescription(BookVideoPlan plan) {
    final buf = StringBuffer()
      ..writeln('📖 ${plan.bookTitle}${plan.author.isNotEmpty ? ' by ${plan.author}' : ''} — Full ${plan.targetMinutes}-Minute Story & Breakdown')
      ..writeln()
      ..writeln('⏱️ Chapters:');

    var elapsed = 0;
    for (final c in plan.chapters) {
      final mins = (elapsed ~/ 60).toString().padLeft(2, '0');
      final secs = (elapsed % 60).toString().padLeft(2, '0');
      buf.writeln('$mins:$secs - Chapter ${c.chapterNumber}: ${c.title}');
      elapsed += c.durationSec;
    }
    return buf.toString();
  }
}
