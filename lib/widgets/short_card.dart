import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../models/short_models.dart';
import '../services/database_service.dart';

// — GENERATED SHORT PREVIEW & SEO EDITOR CARD —
class ShortCard extends StatefulWidget {
  final GeneratedShort item;
  final DatabaseService db;

  const ShortCard({super.key, required this.item, required this.db});

  @override
  State<ShortCard> createState() => _ShortCardState();
}

class _ShortCardState extends State<ShortCard> {
  VideoPlayerController? _controller;
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _tagsCtrl;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.item.seo.title);
    _descCtrl = TextEditingController(text: widget.item.seo.description);
    _tagsCtrl = TextEditingController(text: widget.item.seo.tags.join(', '));

    if (!kIsWeb && widget.item.filePath.isNotEmpty && File(widget.item.filePath).existsSync()) {
      _controller = VideoPlayerController.file(File(widget.item.filePath))
        ..setLooping(true)
        ..initialize().then((_) {
          if (mounted) setState(() => _initialized = true);
        });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  // — SQLITE SAVE, CLIPBOARD COPY & YOUTUBE STUDIO —
  Future<void> _saveEdits() async {
    await widget.db.updateShortSeo(
      widget.item.id,
      _titleCtrl.text,
      _descCtrl.text,
      _tagsCtrl.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved changes to SQLite database!')),
    );
  }

  Future<void> _copySeo() async {
    await Clipboard.setData(
      ClipboardData(text: '${_titleCtrl.text}\n\n${_descCtrl.text}'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Title & trendy description copied!')),
    );
  }

  Future<void> _openYouTubeStudio() async {
    await launchUrl(
      Uri.parse('https://studio.youtube.com'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 680;
    // — 9:16 VIDEO PREVIEW PLAYER —
    final videoBox = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: isWide ? 210 : double.infinity,
            color: Colors.black,
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: _initialized && _controller != null
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        VideoPlayer(_controller!),
                        IconButton(
                          iconSize: 48,
                          color: Colors.white.withValues(alpha: 0.85),
                          icon: Icon(
                            _controller!.value.isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                          ),
                          onPressed: () {
                            setState(() {
                              _controller!.value.isPlaying
                                  ? _controller!.pause()
                                  : _controller!.play();
                            });
                          },
                        ),
                      ],
                    )
                  : const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          '9:16 Short\n(Preview on Mobile/Desktop)',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '⏱ ${widget.item.start}s – ${widget.item.end}s (${widget.item.duration}s)',
          style: const TextStyle(fontSize: 12, color: Colors.white60),
        ),
        if (widget.item.filePath.isNotEmpty)
          SizedBox(
            width: isWide ? 210 : double.infinity,
            child: Text(
              widget.item.fileName,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.white38),
            ),
          ),
      ],
    );

    // — EDITABLE SEO METADATA PANEL —
    final seoBox = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _badge('Short #${widget.item.indexLabel} • Score ${widget.item.score}', Colors.tealAccent),
            _badge(widget.item.reason, Colors.white70),
            _badge('Niche: ${widget.item.seo.niche}', Colors.amberAccent),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(labelText: 'Shorts Title', isDense: true),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _descCtrl,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Trendy Description & Hashtags',
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _tagsCtrl,
          decoration: const InputDecoration(labelText: 'YouTube Tags', isDense: true),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _copySeo,
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy SEO'),
            ),
            OutlinedButton.icon(
              onPressed: _saveEdits,
              icon: const Icon(Icons.save, size: 16),
              label: const Text('Save to SQLite'),
            ),
            FilledButton.icon(
              onPressed: _openYouTubeStudio,
              icon: const Icon(Icons.upload, size: 16),
              label: const Text('Open YouTube Studio'),
            ),
          ],
        ),
      ],
    );

    return Card(
      color: const Color(0xFF131A2A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF27324A)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  videoBox,
                  const SizedBox(width: 18),
                  Expanded(child: seoBox),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  videoBox,
                  const SizedBox(height: 14),
                  seoBox,
                ],
              ),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2337),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF27324A)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }
}
