import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

// — SUBTITLE & YOUTUBE SOURCE MODELS —
class SubtitleCue {
  final double start;
  final double end;
  final String text;

  const SubtitleCue({required this.start, required this.end, required this.text});
}

class DownloadedYouTubeSource {
  final String filePath;
  final String title;
  final String description;
  final List<String> tags;
  final String sourceUrl;
  final int durationSeconds;
  final List<SubtitleCue> subtitles;

  const DownloadedYouTubeSource({
    required this.filePath,
    required this.title,
    required this.description,
    required this.tags,
    required this.sourceUrl,
    required this.durationSeconds,
    required this.subtitles,
  });
}

// — YOUTUBE DOWNLOADER & CAPTION EXTRACTOR —
class YouTubeService {
  Future<DownloadedYouTubeSource> downloadVideo(String url) async {
    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(url);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);

      // Prefer muxed MP4 stream (contains both video + audio) for fast, reliable FFmpeg slicing
      final muxed = manifest.muxed.sortByVideoQuality();
      if (muxed.isEmpty) {
        throw Exception('No muxed MP4 stream available for this YouTube video.');
      }
      final streamInfo = muxed.first;

      final docsDir = await getApplicationDocumentsDirectory();
      final sourcesDir = Directory(p.join(docsDir.path, 'shorts_sources'));
      if (!sourcesDir.existsSync()) {
        sourcesDir.createSync(recursive: true);
      }

      final filePath = p.join(
        sourcesDir.path,
        'yt_${video.id.value}_${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      final file = File(filePath);
      final output = file.openWrite();
      final stream = yt.videos.streamsClient.get(streamInfo);
      await stream.pipe(output);
      await output.flush();
      await output.close();

      // Fetch English closed captions if available
      final subtitles = <SubtitleCue>[];
      try {
        final ccManifest = await yt.videos.closedCaptions.getManifest(video.id);
        final enTracks = ccManifest.getByLanguage('en');
        if (enTracks.isNotEmpty) {
          final track = await yt.videos.closedCaptions.get(enTracks.first);
          for (final caption in track.captions) {
            final startSec = caption.offset.inMilliseconds / 1000.0;
            final endSec = (caption.offset + caption.duration).inMilliseconds / 1000.0;
            final text = caption.text.replaceAll('\n', ' ').trim();
            if (text.isNotEmpty) {
              subtitles.add(SubtitleCue(start: startSec, end: endSec, text: text));
            }
          }
        }
      } catch (_) {
        // Captions are optional
      }

      return DownloadedYouTubeSource(
        filePath: filePath,
        title: video.title,
        description: video.description,
        tags: video.keywords.toList(),
        sourceUrl: video.url,
        durationSeconds: video.duration?.inSeconds ?? 0,
        subtitles: subtitles,
      );
    } finally {
      yt.close();
    }
  }
}
