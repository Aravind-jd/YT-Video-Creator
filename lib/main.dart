import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'models/book_models.dart';
import 'models/short_models.dart';
import 'services/book_story_service.dart';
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
      title: 'YT - Video Creator',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0F19),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF0050),
          secondary: Color(0xFF10B981),
          surface: Color(0xFF111625),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF161D2E),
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

enum InputMode { youtube, file, book }

// — SERVICES & CONTROLLERS —
class _ShortsHomeScreenState extends State<ShortsHomeScreen> {
  final DatabaseService _db = DatabaseService();
  final YouTubeService _yt = YouTubeService();
  final ClipEngineService _clipper = ClipEngineService();
  final SeoService _seo = SeoService();
  final BookStoryService _bookService = BookStoryService();

  final TextEditingController _urlsCtrl = TextEditingController();
  final TextEditingController _topicCtrl = TextEditingController();
  final TextEditingController _bookTitleCtrl = TextEditingController();
  final TextEditingController _bookAuthorCtrl = TextEditingController();
  final TextEditingController _geminiKeyCtrl = TextEditingController(
    text: const String.fromEnvironment('GEMINI_API_KEY'),
  );
  final TextEditingController _pexelsKeyCtrl = TextEditingController(
    text: const String.fromEnvironment('PEXELS_API_KEY'),
  );

  // — GENERATION OPTIONS & STATE —
  InputMode _inputMode = InputMode.youtube;
  PlatformFile? _selectedFile;
  int _targetDuration = 38;
  int _bookMinutes = 22;
  String _bookStyle = 'Storytelling Summary';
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
    _bookTitleCtrl.dispose();
    _bookAuthorCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _pexelsKeyCtrl.dispose();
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

      // — BOOK-TO-VIDEO PIPELINE (20-25 MIN) —
      if (_inputMode == InputMode.book) {
        final bookTitle = _bookTitleCtrl.text.trim();
        if (bookTitle.isEmpty) {
          throw Exception('Please enter a Book Name.');
        }

        if (mounted) {
          setState(() => _statusText = 'Generating $_bookMinutes-min script for "$bookTitle"...');
        }
        final plan = await _bookService.generateBookScript(
          bookTitle: bookTitle,
          author: _bookAuthorCtrl.text.trim(),
          style: _bookStyle,
          targetMinutes: _bookMinutes,
          geminiApiKey: _geminiKeyCtrl.text,
        );

        final chapterDesc = _bookService.buildChapterDescription(plan);
        final seo = await _seo.generateTrendyMetadata(
          sourceTitle: '$bookTitle (${plan.targetMinutes}-Min Full Story & Breakdown)',
          sourceDescription: chapterDesc,
          transcriptSnippet: plan.chapters.map((c) => c.narration).take(2).join(' '),
          clipIndex: 1,
          durationSec: plan.totalDurationSec,
          customTopic: customTopic.isNotEmpty ? customTopic : 'book summary',
        );
        seo.title = '$bookTitle — Full ${plan.targetMinutes}-Minute Story & Breakdown';
        seo.description = '$chapterDesc\n\n${seo.hashtags.where((h) => !h.toLowerCase().contains('short')).join(' ')}';

        var outPath = '';
        if (!kIsWeb) {
          final scenesWithClips = <BookChapterScene>[];
          for (var i = 0; i < plan.chapters.length; i++) {
            final c = plan.chapters[i];
            if (mounted) {
              setState(() => _statusText = 'Fetching stock clip ${i + 1}/${plan.chapters.length} (${c.visualQuery})...');
            }
            final clipPath = await _bookService.fetchPexelsClip(
              query: c.visualQuery,
              pexelsApiKey: _pexelsKeyCtrl.text,
              chapterIndex: c.chapterNumber,
            );
            if (mounted) {
              setState(() => _statusText = 'Synthesizing voiceover ${i + 1}/${plan.chapters.length}...');
            }
            final audioPath = await _bookService.generateChapterVoiceover(
              narration: c.narration,
              geminiApiKey: _geminiKeyCtrl.text,
              chapterIndex: c.chapterNumber,
            );
            scenesWithClips.add(c.copyWith(localClipPath: clipPath, localAudioPath: audioPath));
          }

          outPath = await _bookService.renderBookVideo(
            plan: plan,
            scenesWithClips: scenesWithClips,
            burnSubtitles: _burnCaptions,
            onStatus: (s) {
              if (mounted) setState(() => _statusText = s);
            },
          );
        }

        final bookItem = GeneratedShort(
          id: 'book_${DateTime.now().millisecondsSinceEpoch}',
          indexLabel: '1',
          start: 0,
          end: plan.totalDurationSec.toDouble(),
          duration: plan.totalDurationSec,
          score: 96,
          reason: kIsWeb
              ? '20–25m Book Script & Chapters Ready (Run on Android/Desktop to render MP4)'
              : '${plan.targetMinutes}m Book Video Rendered (${plan.chapters.length} chapters)',
          filePath: outPath,
          fileName: '${bookTitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}_${plan.targetMinutes}m.mp4',
          seo: seo,
        );

        await _db.saveShort(bookItem, sourceTitle: bookTitle);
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

      // — WEB FALLBACK (SEO METADATA ONLY) —
      if (kIsWeb) {
        // Pure Flutter Web cannot run native FFmpegKit binaries inside a browser sandbox;
        // generate SEO & metadata preview or guide user to Android/iOS build for native FFmpeg slicing.
        final title = _inputMode == InputMode.file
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

      if (_inputMode == InputMode.file) {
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
        backgroundColor: const Color(0xFF0E1320),
        elevation: 0,
        title: const Row(
          children: [
            Icon(Icons.play_circle_fill, color: Color(0xFFFF0050)),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'YT - Video Creator',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 960;

          // — DAILY 25 SHORTS QUOTA CARD —
          final quotaCard = Card(
            color: const Color(0xFF0E1320),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF232B3E)),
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
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$used / $limit today ($remaining left)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
          );

          // — INPUT & GENERATION CONTROLS CARD —
          final controlsCard = Card(
            color: const Color(0xFF0E1320),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF232B3E)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<InputMode>(
                    segments: const [
                      ButtonSegment(
                        value: InputMode.youtube,
                        icon: Icon(Icons.link, size: 16),
                        label: Text('YouTube Links'),
                      ),
                      ButtonSegment(
                        value: InputMode.file,
                        icon: Icon(Icons.upload_file, size: 16),
                        label: Text('Video File'),
                      ),
                      ButtonSegment(
                        value: InputMode.book,
                        icon: Icon(Icons.menu_book_rounded, size: 16),
                        label: Text('Book Video (20–25m)'),
                      ),
                    ],
                    selected: {_inputMode},
                    onSelectionChanged: (s) => setState(() => _inputMode = s.first),
                  ),
                  const SizedBox(height: 18),
                  if (_inputMode == InputMode.youtube) ...[
                    const Text(
                      'YouTube Video Link(s) — one per line for batching',
                      style: TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _urlsCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'https://www.youtube.com/watch?v=...',
                        isDense: true,
                      ),
                    ),
                  ] else if (_inputMode == InputMode.file)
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
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Book Name', style: TextStyle(fontSize: 12, color: Colors.white70)),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _bookTitleCtrl,
                                decoration: const InputDecoration(
                                  hintText: 'e.g. Atomic Habits, The Alchemist',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Author (Optional)', style: TextStyle(fontSize: 12, color: Colors.white70)),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _bookAuthorCtrl,
                                decoration: const InputDecoration(
                                  hintText: 'e.g. James Clear',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Gemini API Key (Script)', style: TextStyle(fontSize: 12, color: Colors.white70)),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _geminiKeyCtrl,
                                obscureText: true,
                                decoration: const InputDecoration(hintText: 'AIza...', isDense: true),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Pexels Key (Optional)', style: TextStyle(fontSize: 12, color: Colors.white70)),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _pexelsKeyCtrl,
                                obscureText: true,
                                decoration: const InputDecoration(hintText: 'Leave blank for auto visuals', isDense: true),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),

                  if (_inputMode == InputMode.book)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Book Video Length: ${_bookMinutes}m (20–25 min)',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              Slider(
                                value: _bookMinutes.toDouble(),
                                min: 20,
                                max: 25,
                                divisions: 5,
                                activeColor: const Color(0xFFFF0050),
                                label: '${_bookMinutes}m',
                                onChanged: (v) => setState(() => _bookMinutes = v.round()),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        SizedBox(
                          width: 180,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Narration Style', style: TextStyle(fontSize: 12, color: Colors.white70)),
                              const SizedBox(height: 4),
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: _bookStyle,
                                decoration: const InputDecoration(isDense: true),
                                items: const [
                                  DropdownMenuItem(value: 'Storytelling Summary', child: Text('Storytelling')),
                                  DropdownMenuItem(value: 'Chapter-by-Chapter', child: Text('Chapter-by-Chapter')),
                                  DropdownMenuItem(value: 'Key Lessons & Takeaways', child: Text('Key Lessons')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _bookStyle = v);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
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
                              activeColor: const Color(0xFFFF0050),
                              label: '${_targetDuration}s',
                              onChanged: (v) => setState(() => _targetDuration = v.round()),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 135,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Shorts Count', style: TextStyle(fontSize: 12, color: Colors.white70)),
                            const SizedBox(height: 4),
                            DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: _maxClips,
                              decoration: const InputDecoration(isDense: true),
                              items: [1, 2, 3, 4, 5, 8, 10, 15, 20, 25]
                                  .where((n) => n <= (remaining > 0 ? remaining : 25))
                                  .map((n) => DropdownMenuItem(value: n, child: Text('$n Shorts')))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _maxClips = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('9:16 Vertical Framing', style: TextStyle(fontSize: 12, color: Colors.white70)),
                            const SizedBox(height: 4),
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _framingMode,
                              decoration: const InputDecoration(isDense: true),
                              items: const [
                                DropdownMenuItem(value: 'blur_fit', child: Text('Blur Background Fit')),
                                DropdownMenuItem(value: 'center_crop', child: Text('Center Full Crop')),
                                DropdownMenuItem(value: 'top_crop', child: Text('Top-Focus Crop')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _framingMode = v);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Niche / Topic Boost (Trending Hashtags)',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: Colors.white70),
                            ),
                            const SizedBox(height: 4),
                            TextField(
                              controller: _topicCtrl,
                              decoration: const InputDecoration(
                                hintText: 'e.g. tech tips, finance, cooking',
                                isDense: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('Red Shorts Progress Bar'),
                        selected: _addProgressBar,
                        selectedColor: const Color(0xFF3D1024),
                        checkmarkColor: const Color(0xFFFF80AB),
                        onSelected: (v) => setState(() => _addProgressBar = v),
                      ),
                      FilterChip(
                        label: const Text('Burn Subtitles (if available)'),
                        selected: _burnCaptions,
                        selectedColor: const Color(0xFF3D1024),
                        checkmarkColor: const Color(0xFFFF80AB),
                        onSelected: (v) => setState(() => _burnCaptions = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFF0050),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _loading ? null : _generateShorts,
                      icon: _loading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.bolt, size: 18),
                      label: Text(
                        _loading
                            ? _statusText
                            : (_inputMode == InputMode.book
                                ? 'Generate $_bookMinutes-Min Book Video & SEO'
                                : 'Generate 30–45s Shorts & Trending SEO'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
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
          );

          // — SAVED & GENERATED SHORTS SECTION —
          final shortsSection = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _shorts.isEmpty
                    ? 'Saved & Generated Shorts'
                    : 'Saved & Generated Shorts (${_shorts.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              if (_shorts.isEmpty)
                Card(
                  color: const Color(0xFF0E1320),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFF232B3E)),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                    child: Center(
                      child: Text(
                        'No Shorts generated yet.\nPaste a YouTube link or pick a video file to generate 9:16 Shorts & trending SEO.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, height: 1.5),
                      ),
                    ),
                  ),
                )
              else
                for (final item in _shorts) ...[
                  ShortCard(item: item, db: _db),
                  const SizedBox(height: 12),
                ],
            ],
          );

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1360),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  quotaCard,
                  const SizedBox(height: 16),
                  if (isDesktop)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 4, child: controlsCard),
                        const SizedBox(width: 18),
                        Expanded(flex: 6, child: shortsSection),
                      ],
                    )
                  else ...[
                    controlsCard,
                    const SizedBox(height: 20),
                    shortsSection,
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
