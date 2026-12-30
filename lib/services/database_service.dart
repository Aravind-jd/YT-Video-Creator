import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/short_models.dart';

// — SQLITE PERSISTENCE & DAILY QUOTA SERVICE —
class DatabaseService {
  static const int dailyLimit = 25;
  Database? _db;

  // Fallback in-memory store for Web where sqflite native SQLite isn't available
  final Map<String, int> _webQuota = {};
  final List<GeneratedShort> _webShorts = [];

  String getTodayKey() {
    final now = DateTime.now();
    final y = now.year.toString();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<Database?> _getDb() async {
    if (kIsWeb) return null;
    if (_db != null) return _db!;

    try {
      final dbPath = await getDatabasesPath();
      final fullPath = p.join(dbPath, 'shorts_studio.db');
      _db = await openDatabase(
        fullPath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE daily_quota (
              date TEXT PRIMARY KEY,
              used INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE generated_shorts (
              id TEXT PRIMARY KEY,
              index_label TEXT,
              source_title TEXT,
              source_url TEXT,
              file_path TEXT,
              file_name TEXT,
              start_sec REAL,
              end_sec REAL,
              duration_sec INTEGER,
              score INTEGER,
              reason TEXT,
              title TEXT,
              description TEXT,
              hashtags TEXT,
              tags TEXT,
              niche TEXT,
              created_at TEXT
            )
          ''');
        },
      );
      return _db!;
    } catch (_) {
      return null;
    }
  }

  // — QUOTA TRACKING (25 SHORTS / DAY) —
  Future<QuotaStatus> getQuotaStatus() async {
    final today = getTodayKey();
    final db = await _getDb();
    if (db == null) {
      final used = _webQuota[today] ?? 0;
      return QuotaStatus(
        date: today,
        used: used,
        limit: dailyLimit,
        remaining: (dailyLimit - used).clamp(0, dailyLimit),
      );
    }

    final rows = await db.query(
      'daily_quota',
      where: 'date = ?',
      whereArgs: [today],
      limit: 1,
    );
    final used = rows.isNotEmpty ? (rows.first['used'] as int? ?? 0) : 0;
    return QuotaStatus(
      date: today,
      used: used,
      limit: dailyLimit,
      remaining: (dailyLimit - used).clamp(0, dailyLimit),
    );
  }

  Future<QuotaStatus> recordGenerated(int count) async {
    final today = getTodayKey();
    final current = await getQuotaStatus();
    final newUsed = current.used + count;

    final db = await _getDb();
    if (db == null) {
      _webQuota[today] = newUsed;
    } else {
      await db.insert(
        'daily_quota',
        {'date': today, 'used': newUsed},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    return getQuotaStatus();
  }

  // — GENERATED SHORTS CRUD —
  Future<void> saveShort(GeneratedShort item, {String sourceTitle = '', String sourceUrl = ''}) async {
    final db = await _getDb();
    if (db == null) {
      _webShorts.removeWhere((s) => s.id == item.id);
      _webShorts.insert(0, item);
      return;
    }

    await db.insert(
      'generated_shorts',
      {
        'id': item.id,
        'index_label': item.indexLabel,
        'source_title': sourceTitle,
        'source_url': sourceUrl,
        'file_path': item.filePath,
        'file_name': item.fileName,
        'start_sec': item.start,
        'end_sec': item.end,
        'duration_sec': item.duration,
        'score': item.score,
        'reason': item.reason,
        'title': item.seo.title,
        'description': item.seo.description,
        'hashtags': item.seo.hashtags.join(' '),
        'tags': item.seo.tags.join(', '),
        'niche': item.seo.niche,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<GeneratedShort>> getSavedShorts() async {
    final db = await _getDb();
    if (db == null) return List.unmodifiable(_webShorts);

    final rows = await db.query(
      'generated_shorts',
      orderBy: 'created_at DESC',
      limit: 50,
    );

    return rows.map((r) {
      return GeneratedShort(
        id: r['id']?.toString() ?? '',
        indexLabel: r['index_label']?.toString() ?? '1',
        start: (r['start_sec'] as num?)?.toDouble() ?? 0,
        end: (r['end_sec'] as num?)?.toDouble() ?? 35,
        duration: (r['duration_sec'] as num?)?.toInt() ?? 35,
        score: (r['score'] as num?)?.toInt() ?? 0,
        reason: r['reason']?.toString() ?? '',
        filePath: r['file_path']?.toString() ?? '',
        fileName: r['file_name']?.toString() ?? 'short.mp4',
        seo: ShortSeo(
          title: r['title']?.toString() ?? '',
          description: r['description']?.toString() ?? '',
          hashtags: (r['hashtags']?.toString() ?? '')
              .split(' ')
              .where((e) => e.isNotEmpty)
              .toList(),
          tags: (r['tags']?.toString() ?? '')
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
          niche: r['niche']?.toString() ?? 'general',
          liveTrendingQueries: const [],
        ),
      );
    }).toList();
  }

  Future<void> updateShortSeo(
    String id,
    String title,
    String description,
    String tagsCsv, {
    String? filePath,
  }) async {
    final db = await _getDb();
    if (db == null) {
      final idx = _webShorts.indexWhere((s) => s.id == id);
      if (idx != -1) {
        _webShorts[idx].seo.title = title;
        _webShorts[idx].seo.description = description;
        _webShorts[idx].seo.tags = tagsCsv
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      return;
    }
    final values = <String, Object?>{
      'title': title,
      'description': description,
      'tags': tagsCsv,
    };
    if (filePath != null && filePath.isNotEmpty) {
      values['file_path'] = filePath;
    }
    await db.update(
      'generated_shorts',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
