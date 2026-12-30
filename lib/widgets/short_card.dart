import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../models/short_models.dart';
import '../services/database_service.dart';
import '../services/youtube_upload_service.dart';

// — GENERATED SHORT PREVIEW & SEO EDITOR CARD —
class ShortCard extends StatefulWidget {
  final GeneratedShort item;
  final DatabaseService db;

  const ShortCard({super.key, required this.item, required this.db});

  @override
  State<ShortCard> createState() => _ShortCardState();
}

class _ShortCardState extends State<ShortCard> {
  final YouTubeUploadService _uploader = YouTubeUploadService();
  VideoPlayerController? _controller;
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _tagsCtrl;
  late String _currentFilePath;
  bool _initialized = false;
  bool _uploading = false;
  double _uploadProgress = 0;

  @override
  void initState() {
    super.initState();
    _currentFilePath = widget.item.filePath;
    _titleCtrl = TextEditingController(text: widget.item.seo.title);
    _descCtrl = TextEditingController(text: widget.item.seo.description);
    _tagsCtrl = TextEditingController(text: widget.item.seo.tags.join(', '));

    if (!kIsWeb && _currentFilePath.isNotEmpty && File(_currentFilePath).existsSync()) {
      _controller = VideoPlayerController.file(File(_currentFilePath))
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

  // — SAVE VIDEO TO DEVICE & METADATA TO SQLITE —
  Future<void> _saveToDeviceAndSqlite() async {
    String? savedDevicePath;

    if (!kIsWeb && _currentFilePath.isNotEmpty && File(_currentFilePath).existsSync()) {
      final targetDir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Choose folder to save Short video',
      );

      if (targetDir != null && targetDir.isNotEmpty) {
        final destPath = p.join(targetDir, widget.item.fileName);
        if (destPath != _currentFilePath) {
          await File(_currentFilePath).copy(destPath);
        }
        savedDevicePath = destPath;
        if (mounted) {
          setState(() => _currentFilePath = destPath);
        }
      }
    }

    await widget.db.updateShortSeo(
      widget.item.id,
      _titleCtrl.text,
      _descCtrl.text,
      _tagsCtrl.text,
      filePath: savedDevicePath,
    );

    if (!mounted) return;
    final msg = savedDevicePath != null
        ? 'Saved video to $savedDevicePath & updated SQLite!'
        : (kIsWeb
            ? 'SEO metadata saved! (Run on Android/iOS/Desktop to export .mp4 to device)'
            : 'Saved SEO changes to SQLite database!');

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
    );
  }

  // — CLIPBOARD SEO COPY —
  Future<void> _copySeo() async {
    await Clipboard.setData(
      ClipboardData(text: '${_titleCtrl.text}\n\n${_descCtrl.text}'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Title & trendy description copied!')),
    );
  }

  // — DIRECT YOUTUBE CHANNEL UPLOAD (DATA API V3) —
  Future<void> _uploadToYouTube() async {
    if (kIsWeb || _currentFilePath.isEmpty || !File(_currentFilePath).existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No rendered .mp4 file found. Generate the Short on Android/iOS/Desktop to upload directly to YouTube.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    final tokenCtrl = TextEditingController();
    var privacy = 'private';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF131A2A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF27324A)),
          ),
          title: const Row(
            children: [
              Icon(Icons.cloud_upload_rounded, color: Color(0xFFFF0050)),
              SizedBox(width: 10),
              Text('Upload Short to YouTube', style: TextStyle(fontSize: 17)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Title: ${_titleCtrl.text}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: privacy,
                  decoration: const InputDecoration(labelText: 'Visibility', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'private', child: Text('Private (Draft / Review)')),
                    DropdownMenuItem(value: 'unlisted', child: Text('Unlisted')),
                    DropdownMenuItem(value: 'public', child: Text('Public')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => privacy = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'YouTube OAuth 2.0 Access Token',
                    hintText: 'ya29.a0...',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(
                        'https://developers.google.com/oauthplayground/#step1&scopes=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fyoutube.upload',
                      ),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new, size: 14),
                    label: const Text('Get OAuth Token (YouTube Upload Scope)', style: TextStyle(fontSize: 12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF0050)),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.upload, size: 16),
              label: const Text('Upload Now'),
            ),
          ],
        ),
      ),
    );

    final token = tokenCtrl.text.trim();
    tokenCtrl.dispose();
    if (confirmed != true || token.isEmpty) return;

    setState(() {
      _uploading = true;
      _uploadProgress = 0.1;
    });

    try {
      final tags = _tagsCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final result = await _uploader.uploadShort(
        accessToken: token,
        filePath: _currentFilePath,
        title: _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        tags: tags,
        privacyStatus: privacy,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Uploaded to YouTube! ${result.videoUrl}'),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => launchUrl(
              Uri.parse(result.videoUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade900,
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadProgress = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 640;

    // — 9:16 VIDEO PREVIEW PLAYER —
    final videoBox = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: isWide ? 210 : double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF161D2E),
              border: Border.all(color: const Color(0xFF27324A)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: _initialized && _controller != null
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        VideoPlayer(_controller!),
                        IconButton(
                          iconSize: 48,
                          color: Colors.white.withValues(alpha: 0.9),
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
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 118,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF1E3A5F), Color(0xFF3B1D4A)],
                            ),
                          ),
                          child: const Center(
                            child: CircleAvatar(
                              radius: 22,
                              backgroundColor: Colors.white,
                              child: Icon(Icons.play_arrow_rounded, color: Color(0xFF0B0F19), size: 28),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 24,
                          child: Text(
                            'PART - ${widget.item.indexLabel}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 4,
                            color: const Color(0xFF27324A),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: 0.35,
                              child: Container(color: const Color(0xFFFF0050)),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '♡ ${widget.item.start}s – ${widget.item.end}s (${widget.item.duration}s)',
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        if (widget.item.fileName.isNotEmpty)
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
            _badge('Short #${widget.item.indexLabel} • Score ${widget.item.score}', Colors.white70),
            _badge(widget.item.reason, Colors.white70),
            _badge('Niche: ${widget.item.seo.niche}', Colors.amberAccent),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Shorts Title', style: TextStyle(fontSize: 12, color: Colors.white70)),
        const SizedBox(height: 4),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(isDense: true),
        ),
        const SizedBox(height: 12),
        const Text('Trendy Description & Hashtags', style: TextStyle(fontSize: 12, color: Colors.white70)),
        const SizedBox(height: 4),
        TextField(
          controller: _descCtrl,
          maxLines: 5,
          decoration: const InputDecoration(isDense: true),
        ),
        const SizedBox(height: 12),
        const Text('YouTube Tags', style: TextStyle(fontSize: 12, color: Colors.white70)),
        const SizedBox(height: 4),
        TextField(
          controller: _tagsCtrl,
          decoration: const InputDecoration(isDense: true),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _copySeo,
              icon: const Icon(Icons.copy, size: 15),
              label: const Text('Copy SEO'),
            ),
            OutlinedButton.icon(
              onPressed: _saveToDeviceAndSqlite,
              icon: const Icon(Icons.save, size: 15),
              label: const Text('Save to SQLite'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_uploading)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              value: _uploadProgress,
              backgroundColor: const Color(0xFF1A2337),
              color: const Color(0xFFFF0050),
            ),
          ),
        Center(
          child: SizedBox(
            width: isWide ? 220 : double.infinity,
            height: 40,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF0050),
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              onPressed: _uploading ? null : _uploadToYouTube,
              icon: _uploading
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.cloud_upload_rounded, size: 17),
              label: Text(_uploading ? 'Uploading...' : 'Upload to YouTube'),
            ),
          ),
        ),
      ],
    );

    return Card(
      color: const Color(0xFF0E1320),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF232B3E)),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161D2E),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF27324A)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }
}
