import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'models/short_models.dart';
import 'services/clip_engine_service.dart';
import 'services/database_service.dart';
import 'services/seo_service.dart';
import 'services/youtube_service.dart';
import 'widgets/short_card.dart';

// — APP ENTRYPOINT & THEME —
void main() {
  runApp(const ShortsStudioApp());
}

class ShortsStudioApp extends StatelessWidget {
  const ShortsStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Video Creator — Pure Flutter + SQLite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0F19),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF0050),
          secondary: Color(0xFF10B981),
          surface: Color(0xFF131A2A),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF1A2337),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF27324A)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF27324A)),
          ),
        ),
      ),
      home: const ShortsHomeScreen(),
    );
  }
}

class ShortsHomeScreen extends StatefulWidget {
  const ShortsHomeScreen({super.key});

  @override
  State<ShortsHomeScreen> createState() => _ShortsHomeScreenState();
}

// — SERVICES & CONTROLLERS —
class _ShortsHomeScreenState extends State<ShortsHomeScreen> {
  final DatabaseService _db = DatabaseService();
  final YouTubeService _yt = YouTubeService();
  final ClipEngineService _clipper = ClipEngineService();
  final SeoService _seo = SeoService();

  final TextEditingController _urlsCtrl = TextEditingController();
  final TextEditingController _topicCtrl = TextEditingController();

  // — GENERATION OPTIONS & STATE —
  bool _useFileMode = false;
  PlatformFile? _selectedFile;
  int _targetDuration = 38;
  int _maxClips = 5;
  String _framingMode = 'blur_fit';
  bool _addProgressBar = true;
  bool _burnCaptions = false;

  bool _loading = false;
  String _statusText = '';
  String? _error;
  QuotaStatus? _quota;
  List<GeneratedShort> _shorts = [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _urlsCtrl.dispose();
    _topicCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final q = await _db.getQuotaStatus();
    final saved = await _db.getSavedShorts();
    if (mounted) {
      setState(() {
        _quota = q;
        _shorts = saved;
        if (_maxClips > q.remaining && q.remaining > 0) {
          _maxClips = q.remaining;
        }
      });
    }
  }

  Future<void> _pickVideoFile() async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    if (files.isNotEmpty) {
      setState(() => _selectedFile = files.first);
    }
  }

  // — SHORTS GENERATION PIPELINE —
  Future<void> _generateShorts() async {
    setState(() {
      _loading = true;
      _error = null;
      _statusText = 'Checking daily 25-video quota...';
    });

    try {
      final quota = await _db.getQuotaStatus();
      if (quota.remaining <= 0) {
        throw Exception('Daily limit of ${quota.limit} Shorts reached for ${quota.date}.');
      }

      final targetTotal = _maxClips.clamp(1, quota.remaining);
      final customTopic = _topicCtrl.text.trim();

      // — WEB FALLBACK (SEO METADATA ONLY) —
      if (kIsWeb) {
        // Pure Flutter Web cannot run native FFmpegKit binaries inside a browser sandbox;
        // generate SEO & metadata preview or guide user to Android/iOS build for native FFmpeg slicing.
        final title = _useFileMode
            ? (_selectedFile?.name ?? 'Uploaded Video')
            : (_urlsCtrl.text.trim().split(RegExp(r'[\r\n,]+')).first);
        if (title.isEmpty) throw Exception('Please provide a YouTube link or video file.');

        final seo = await _seo.generateTrendyMetadata(
          sourceTitle: title,
          durationSec: _targetDuration,
          customTopic: customTopic,
        );
        final item = GeneratedShort(
          id: 'web_${DateTime.now().millisecondsSinceEpoch}',
          indexLabel: '1',
          start: 0,
          end: _targetDuration.toDouble(),
          duration: _targetDuration,
          score: 90,
          reason: 'SEO & Hashtags Ready (Run on Android/iOS for native FFmpeg MP4 slicing)',
          filePath: '',
          fileName: 'short_1_${_targetDuration}s.mp4',
          seo: seo,
        );
        await _db.saveShort(item, sourceTitle: title);
        final updatedQuota = await _db.recordGenerated(1);
        final all = await _db.getSavedShorts();
        if (mounted) {
          setState(() {
            _quota = updatedQuota;
            _shorts = all;
          });
        }
        return;
      }

      // — SOURCE INGESTION (LOCAL FILE OR YOUTUBE BATCH) —
      final sources = <({
        String path,
        String title,
        String desc,
        List<String> tags,
        String url,
        List<SubtitleCue> subs,
      })>[];

      if (_useFileMode) {
        if (_selectedFile?.path == null) {
          throw Exception('Please select a local video file.');
        }
        sources.add((
          path: _selectedFile!.path!,
          title: p.basenameWithoutExtension(_selectedFile!.name).replaceAll(RegExp(r'[_-]+'), ' '),
          desc: '',
          tags: const [],
          url: '',
          subs: const [],
        ));
      } else {
        final urls = _urlsCtrl.text
            .split(RegExp(r'[\r\n,]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (urls.isEmpty) {
          throw Exception('Please enter at least one YouTube video link.');
        }

        for (var i = 0; i < urls.length; i++) {
          if (mounted) {
            setState(() => _statusText = 'Downloading YouTube video ${i + 1}/${urls.length}...');
          }
          final dl = await _yt.downloadVideo(urls[i]);
          sources.add((
            path: dl.filePath,
            title: dl.title,
            desc: dl.description,
            tags: dl.tags,
            url: dl.sourceUrl,
            subs: dl.subtitles,
          ));
        }
      }

      // — AUDIO ANALYSIS, CLIP SCORING & 9:16 RENDERING —
      var generatedCount = 0;
      final clipsPerSource = (targetTotal / sources.length).ceil().clamp(1, targetTotal);

      for (final src in sources) {
        if (generatedCount >= targetTotal) break;
        if (mounted) setState(() => _statusText = 'Analyzing audio signals for "${src.title}"...');

        final probe = await _clipper.probeVideo(src.path);
        final silences = await _clipper.detectSilences(src.path);
        final remainingForJob = targetTotal - generatedCount;

        final candidates = _clipper.selectBestClips(
          duration: probe.duration,
          silences: silences,
          subtitles: src.subs,
          targetDuration: _targetDuration,
          maxClips: clipsPerSource < remainingForJob ? clipsPerSource : remainingForJob,
        );

        for (final c in candidates) {
          generatedCount++;
          final fileName = 'short_${DateTime.now().millisecondsSinceEpoch}_${c.duration}s.mp4';
          if (mounted) {
            setState(() => _statusText = 'Rendering 9:16 Short $generatedCount/$targetTotal (${c.duration}s)...');
          }

          final outPath = await _clipper.renderShortClip(
            inputPath: src.path,
            fileName: fileName,
            start: c.start,
            duration: c.duration,
            framingMode: _framingMode,
            subtitles: src.subs,
            burnCaptions: _burnCaptions,
            addProgressBar: _addProgressBar,
            hasAudio: probe.hasAudio,
          );

          final seo = await _seo.generateTrendyMetadata(
            sourceTitle: src.title,
            sourceDescription: src.desc,
            sourceTags: src.tags,
            sourceUrl: src.url,
            transcriptSnippet: c.transcriptSnippet,
            clipIndex: generatedCount,
            durationSec: c.duration,
            customTopic: customTopic,
          );

          final shortItem = GeneratedShort(
            id: '${DateTime.now().millisecondsSinceEpoch}_$generatedCount',
            indexLabel: '$generatedCount',
            start: c.start,
            end: c.end,
            duration: c.duration,
            score: c.score,
            reason: c.reason,
            filePath: outPath,
            fileName: fileName,
            seo: seo,
          );

          await _db.saveShort(shortItem, sourceTitle: src.title, sourceUrl: src.url);
        }
      }

      final updatedQuota = await _db.recordGenerated(generatedCount);
      final allSaved = await _db.getSavedShorts();

      if (mounted) {
        setState(() {
          _quota = updatedQuota;
          _shorts = allSaved;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusText = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final used = _quota?.used ?? 0;
    final limit = _quota?.limit ?? 25;
    final remaining = _quota?.remaining ?? 25;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF131A2A),
        title: const Row(
          children: [
            Icon(Icons.play_circle_fill, color: Color(0xFFFF0050)),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Video Creator — Pure Flutter + SQLite',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // — DAILY 25 SHORTS QUOTA CARD —
              Card(
                color: const Color(0xFF131A2A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFF27324A)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Daily SQLite Quota (Up to 25 Shorts/day)',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$used / $limit today ($remaining left)',
                            style: const TextStyle(
                              color: Colors.tealAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: (used / limit).clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: const Color(0xFF1A2337),
                          color: remaining > 0 ? const Color(0xFFFF0050) : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // — INPUT & GENERATION CONTROLS CARD —
              Card(
                color: const Color(0xFF131A2A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFF27324A)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.link),
                            label: Text('YouTube Links (Batch)'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.upload_file),
                            label: Text('Video File'),
                          ),
                        ],
                        selected: {_useFileMode},
                        onSelectionChanged: (s) => setState(() => _useFileMode = s.first),
                      ),
                      const SizedBox(height: 16),
                      if (!_useFileMode)
                        TextField(
                          controller: _urlsCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'YouTube Video Link(s) — one per line for batching',
                            hintText: 'https://www.youtube.com/watch?v=...\nhttps://www.youtube.com/watch?v=...',
                          ),
                        )
                      else
                        Row(
                          children: [
                            ElevatedButton.icon(
                              onPressed: _pickVideoFile,
                              icon: const Icon(Icons.video_library),
                              label: const Text('Choose Video File'),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _selectedFile?.name ?? 'No file selected (MP4, MOV, MKV, WebM)',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 18),

                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Short Duration: ${_targetDuration}s (30s–45s)',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Slider(
                                  value: _targetDuration.toDouble(),
                                  min: 30,
                                  max: 45,
                                  divisions: 15,
                                  label: '${_targetDuration}s',
                                  onChanged: (v) => setState(() => _targetDuration = v.round()),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 150,
                            child: DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: _maxClips,
                              decoration: const InputDecoration(labelText: 'Shorts Count'),
                              items: [1, 2, 3, 4, 5, 8, 10, 15, 20, 25]
                                  .where((n) => n <= (remaining > 0 ? remaining : 25))
                                  .map((n) => DropdownMenuItem(value: n, child: Text('$n Shorts')))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _maxClips = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Wrap(
                        spacing: 14,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: 260,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _framingMode,
                              decoration: const InputDecoration(labelText: '9:16 Vertical Framing'),
                              items: const [
                                DropdownMenuItem(value: 'blur_fit', child: Text('Blur Background Fit')),
                                DropdownMenuItem(value: 'center_crop', child: Text('Center Full Crop')),
                                DropdownMenuItem(value: 'top_crop', child: Text('Top-Focus Crop')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _framingMode = v);
                              },
                            ),
                          ),
                          SizedBox(
                            width: 280,
                            child: TextField(
                              controller: _topicCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Niche / Topic Boost (Trending Hashtags)',
                                hintText: 'e.g. tech tips, finance, cooking',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Wrap(
                        spacing: 16,
                        children: [
                          FilterChip(
                            label: const Text('Red Shorts Progress Bar'),
                            selected: _addProgressBar,
                            onSelected: (v) => setState(() => _addProgressBar = v),
                          ),
                          FilterChip(
                            label: const Text('Burn Subtitles (if available)'),
                            selected: _burnCaptions,
                            onSelected: (v) => setState(() => _burnCaptions = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: _loading ? null : _generateShorts,
                          icon: _loading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.bolt),
                          label: Text(
                            _loading
                                ? _statusText
                                : 'Generate 30–45s Shorts & Trending SEO',
                          ),
                        ),
                      ),

                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.redAccent),
                          ),
                          child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // — SAVED & GENERATED SHORTS LIST —
              if (_shorts.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Saved & Generated Shorts (${_shorts.length})',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                for (final item in _shorts) ...[
                  ShortCard(item: item, db: _db),
                  const SizedBox(height: 12),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
