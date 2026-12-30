import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'youtube_service.dart';

// — SILENCE & CLIP CANDIDATE MODELS —
class SilenceInterval {
  final double start;
  final double end;
  const SilenceInterval({required this.start, required this.end});
}

class ClipCandidate {
  final int index;
  final double start;
  final double end;
  final int duration;
  final int score;
  final String reason;
  final String transcriptSnippet;

  const ClipCandidate({
    required this.index,
    required this.start,
    required this.end,
    required this.duration,
    required this.score,
    required this.reason,
    required this.transcriptSnippet,
  });
}

// — FFMPEG CLIP ENGINE & SCORING —
class ClipEngineService {
  static const _hookWords = [
    'secret', 'mistake', 'never', 'always', 'best', 'worst', 'how', 'why',
    'what', 'top', 'hack', 'tip', 'truth', 'stop', 'fast', 'easy', 'money',
    'free', 'viral', 'important', 'rule', 'step', 'watch', 'wait', 'look',
  ];

  int clampShortDuration(int requested, double videoDuration) {
    if (videoDuration > 0 && videoDuration < 30) {
      return videoDuration.floor().clamp(5, 29);
    }
    return requested.clamp(30, 45);
  }

  Future<({double duration, bool hasAudio})> probeVideo(String filePath) async {
    if (kIsWeb) {
      throw UnsupportedError('FFmpeg native rendering runs on Android, iOS, and macOS.');
    }
    final session = await FFprobeKit.getMediaInformation(filePath);
    final info = session.getMediaInformation();
    final durStr = info?.getDuration();
    final duration = double.tryParse(durStr ?? '') ?? 0.0;
    final streams = info?.getStreams() ?? [];
    final hasAudio = streams.any((s) => s.getType() == 'audio');
    return (duration: duration, hasAudio: hasAudio);
  }

  Future<List<SilenceInterval>> detectSilences(String filePath) async {
    try {
      final session = await FFmpegKit.execute(
        '-i "$filePath" -af silencedetect=noise=-30dB:d=0.45 -f null -',
      );
      final logs = await session.getAllLogsAsString() ?? '';
      final silences = <SilenceInterval>[];
      double? currentStart;

      for (final line in logs.split('\n')) {
        final startMatch = RegExp(r'silence_start:\s*([\d.]+)').firstMatch(line);
        if (startMatch != null) {
          currentStart = double.tryParse(startMatch.group(1) ?? '');
        }
        final endMatch = RegExp(
          r'silence_end:\s*([\d.]+)\s*\|\s*silence_duration:\s*([\d.]+)',
        ).firstMatch(line);
        if (endMatch != null) {
          final end = double.tryParse(endMatch.group(1) ?? '') ?? 0;
          final dur = double.tryParse(endMatch.group(2) ?? '') ?? 0;
          silences.add(SilenceInterval(
            start: currentStart ?? (end - dur).clamp(0, end),
            end: end,
          ));
          currentStart = null;
        }
      }
      return silences;
    } catch (_) {
      return [];
    }
  }

  // — SMART CLIP WINDOW SCORING & SELECTION —
  List<ClipCandidate> selectBestClips({
    required double duration,
    required List<SilenceInterval> silences,
    required List<SubtitleCue> subtitles,
    required int targetDuration,
    required int maxClips,
  }) {
    final clipLen = clampShortDuration(targetDuration, duration).toDouble();
    if (duration <= clipLen + 2) {
      return [
        ClipCandidate(
          index: 1,
          start: 0,
          end: duration.clamp(1, clipLen),
          duration: duration.clamp(1, clipLen).round(),
          score: 100,
          reason: 'Full video fits within Short duration',
          transcriptSnippet: subtitles.map((s) => s.text).join(' '),
        ),
      ];
    }

    final step = ((duration - clipLen) / 24).floor().clamp(5, 60).toDouble();
    final candidates = <ClipCandidate>[];

    for (double start = 0; start + clipLen <= duration; start += step) {
      var snappedStart = start;
      for (final s in silences) {
        if ((s.end - start).abs() <= 3.0 && s.end + clipLen <= duration) {
          snappedStart = s.end;
          break;
        }
      }
      final end = (snappedStart + clipLen).clamp(0.0, duration);
      final actualLen = end - snappedStart;
      if (actualLen < (duration < 30 ? duration : 30)) continue;

      var silenceTime = 0.0;
      for (final s in silences) {
        if (s.end > snappedStart && s.start < end) {
          final overlapEnd = s.end < end ? s.end : end;
          final overlapStart = s.start > snappedStart ? s.start : snappedStart;
          silenceTime += (overlapEnd - overlapStart).clamp(0.0, actualLen);
        }
      }
      final speechRatio = (1.0 - (silenceTime / actualLen)).clamp(0.0, 1.0);
      final audioScore = speechRatio * 55;

      final windowSubs = subtitles.where((s) => s.end > snappedStart && s.start < end).toList();
      final snippet = windowSubs.map((s) => s.text).join(' ');
      var hookScore = 15.0;
      if (snippet.isNotEmpty) {
        final lower = snippet.toLowerCase();
        final hits = _hookWords.where((w) => lower.contains(w)).length;
        final hasNum = RegExp(r'\d+').hasMatch(lower) ? 6 : 0;
        final hasQ = lower.contains('?') ? 6 : 0;
        hookScore = (10 + hits * 4 + hasNum + hasQ).clamp(0, 45).toDouble();
      }

      final totalScore = (audioScore + hookScore).round();
      final reasons = <String>[];
      if (speechRatio > 0.78) reasons.add('High vocal/audio energy');
      if (hookScore >= 22) reasons.add('Strong hook keywords');
      if (reasons.isEmpty) reasons.add('Balanced pacing segment');

      candidates.add(ClipCandidate(
        index: 0,
        start: double.parse(snappedStart.toStringAsFixed(2)),
        end: double.parse(end.toStringAsFixed(2)),
        duration: actualLen.round(),
        score: totalScore,
        reason: reasons.join(' • '),
        transcriptSnippet: snippet.length > 260 ? snippet.substring(0, 260) : snippet,
      ));
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    final selected = <ClipCandidate>[];
    for (final c in candidates) {
      final overlaps = selected.any((s) => !(c.end <= s.start + 4 || c.start >= s.end - 4));
      if (!overlaps) selected.add(c);
      if (selected.length >= maxClips) break;
    }

    selected.sort((a, b) => a.start.compareTo(b.start));
    return [
      for (var i = 0; i < selected.length; i++)
        ClipCandidate(
          index: i + 1,
          start: selected[i].start,
          end: selected[i].end,
          duration: selected[i].duration,
          score: selected[i].score,
          reason: selected[i].reason,
          transcriptSnippet: selected[i].transcriptSnippet,
        ),
    ];
  }

  String _toSrtTime(double sec) {
    final s = sec < 0 ? 0.0 : sec;
    final hrs = (s / 3600).floor();
    final mins = ((s % 3600) / 60).floor();
    final secs = (s % 60).floor();
    final ms = ((s % 1) * 1000).floor();
    return '${hrs.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')},'
        '${ms.toString().padLeft(3, '0')}';
  }

  // — 9:16 VERTICAL RENDERING & SUBTITLE BURN —
  Future<String> renderShortClip({
    required String inputPath,
    required String fileName,
    required double start,
    required int duration,
    required String framingMode,
    required List<SubtitleCue> subtitles,
    required bool burnCaptions,
    required bool addProgressBar,
    required bool hasAudio,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final outDir = Directory(p.join(docsDir.path, 'generated_shorts'));
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    final outputPath = p.join(outDir.path, fileName);

    String? srtPath;
    if (burnCaptions && subtitles.isNotEmpty) {
      final cues = <String>[];
      var idx = 1;
      for (final s in subtitles) {
        if (s.end > start && s.start < start + duration) {
          final relStart = (s.start - start).clamp(0.0, duration.toDouble());
          final relEnd = (s.end - start).clamp(0.0, duration.toDouble());
          cues.add('$idx\n${_toSrtTime(relStart)} --> ${_toSrtTime(relEnd)}\n${s.text}\n');
          idx++;
        }
      }
      if (cues.isNotEmpty) {
        srtPath = outputPath.replaceAll(RegExp(r'\.mp4$', caseSensitive: false), '.srt');
        File(srtPath).writeAsStringSync(cues.join('\n'));
      }
    }

    String baseFilter;
    if (framingMode == 'center_crop') {
      baseFilter = '[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1[v0]';
    } else if (framingMode == 'top_crop') {
      baseFilter = '[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920:(iw-1080)/2:0,setsar=1[v0]';
    } else {
      baseFilter =
          '[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,boxblur=20:5,eq=brightness=-0.12[bg];'
          '[0:v]scale=1080:-2,setsar=1[fg];'
          '[bg][fg]overlay=(W-w)/2:(H-h)/2[v0]';
    }

    final parts = <String>[baseFilter];
    var current = '[v0]';

    if (addProgressBar) {
      parts.add(
        "color=c=#ff0050:s=1080x10:d=$duration[bar];"
        "$current[bar]overlay=x='(W*t/$duration)-W':y=H-10:shortest=1[v1]",
      );
      current = '[v1]';
    }

    if (srtPath != null) {
      final esc = srtPath.replaceAll('\\', '/').replaceAll(':', '\\:');
      parts.add(
        "${current}subtitles='$esc':force_style='FontName=Arial,FontSize=15,Bold=1,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,Outline=2,Alignment=2,MarginV=120'[vout]",
      );
      current = '[vout]';
    }

    final audioMap = hasAudio ? '-map 0:a:0? -c:a aac -b:a 128k -ar 44100' : '-an';
    final cmd = '-y -ss $start -i "$inputPath" -t $duration '
        '-filter_complex "${parts.join(';')}" -map "$current" $audioMap '
        '-c:v libx264 -preset veryfast -crf 22 -pix_fmt yuv420p -r 30 -movflags +faststart "$outputPath"';

    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();

    if (srtPath != null && File(srtPath).existsSync()) {
      File(srtPath).deleteSync();
    }

    if (!ReturnCode.isSuccess(rc)) {
      final logs = await session.getAllLogsAsString();
      throw Exception('FFmpeg render failed: ${logs?.split('\n').last ?? 'Unknown error'}');
    }

    return outputPath;
  }
}
