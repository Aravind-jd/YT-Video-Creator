// — DAILY QUOTA MODEL —
class QuotaStatus {
  final String date;
  final int used;
  final int limit;
  final int remaining;

  const QuotaStatus({
    required this.date,
    required this.used,
    required this.limit,
    required this.remaining,
  });
}

// — GENERATED SEO METADATA MODEL —
class ShortSeo {
  String title;
  String description;
  List<String> hashtags;
  List<String> tags;
  String niche;
  List<String> liveTrendingQueries;

  ShortSeo({
    required this.title,
    required this.description,
    required this.hashtags,
    required this.tags,
    required this.niche,
    required this.liveTrendingQueries,
  });
}

// — GENERATED SHORT CLIP MODEL —
class GeneratedShort {
  final String id;
  final String indexLabel;
  final double start;
  final double end;
  final int duration;
  final int score;
  final String reason;
  final String filePath;
  final String fileName;
  final ShortSeo seo;

  GeneratedShort({
    required this.id,
    required this.indexLabel,
    required this.start,
    required this.end,
    required this.duration,
    required this.score,
    required this.reason,
    required this.filePath,
    required this.fileName,
    required this.seo,
  });
}
