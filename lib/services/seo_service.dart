import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/short_models.dart';

// — TRENDING SEO & HASHTAG GENERATOR —
class SeoService {
  static const _stopWords = {
    'the', 'a', 'an', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'for', 'of',
    'with', 'by', 'from', 'is', 'are', 'was', 'were', 'be', 'been', 'being',
    'have', 'has', 'had', 'do', 'does', 'did', 'will', 'would', 'could',
    'should', 'may', 'might', 'must', 'this', 'that', 'these', 'those', 'i',
    'you', 'he', 'she', 'it', 'we', 'they', 'my', 'your', 'his', 'her', 'its',
    'our', 'their', 'me', 'him', 'us', 'them', 'what', 'which', 'who', 'whom',
    'when', 'where', 'why', 'how', 'all', 'each', 'every', 'both', 'few',
    'more', 'most', 'other', 'some', 'such', 'no', 'nor', 'not', 'only', 'own',
    'same', 'so', 'than', 'too', 'very', 'just', 'can', 'about', 'into',
    'over', 'after', 'out', 'up', 'down', 'off', 'then', 'here', 'there',
    'video', 'youtube', 'subscribe', 'like', 'share', 'channel', 'watch',
    'link', 'https', 'http', 'www', 'com',
  };

  static const _nicheHashtags = <String, List<String>>{
    'tech': ['#TechTips', '#TechShorts', '#Coding', '#Software', '#Gadgets', '#Innovation'],
    'finance': ['#FinanceTips', '#MoneyMatters', '#Investing', '#WealthBuilding', '#SideHustle'],
    'business': ['#Entrepreneur', '#BusinessTips', '#Startup', '#Marketing', '#SuccessMindset'],
    'gaming': ['#GamingShorts', '#Gameplay', '#Gamer', '#ProPlays', '#Esports'],
    'fitness': ['#FitnessMotivation', '#Workout', '#GymLife', '#HealthTips', '#FitnessShorts'],
    'cooking': ['#FoodShorts', '#Recipe', '#CookingTips', '#Foodie', '#EasyRecipes'],
    'education': ['#LearnOnYouTube', '#DidYouKnow', '#Facts', '#StudyTips', '#Explained'],
    'motivation': ['#Motivation', '#Mindset', '#DailyMotivation', '#SelfImprovement', '#Discipline'],
    'entertainment': ['#Entertainment', '#MustWatch', '#FYP', '#TrendingNow', '#ViralMoment'],
  };

  static const _nicheKeywords = <String, List<String>>{
    'tech': ['code', 'coding', 'app', 'software', 'tech', 'phone', 'laptop', 'gadget', 'flutter', 'dart'],
    'finance': ['money', 'invest', 'stock', 'crypto', 'finance', 'income', 'earn', 'profit', 'tax'],
    'business': ['business', 'startup', 'marketing', 'sales', 'brand', 'customer', 'founder'],
    'gaming': ['game', 'gaming', 'play', 'fps', 'rank', 'boss', 'clutch', 'stream'],
    'fitness': ['workout', 'gym', 'fitness', 'muscle', 'cardio', 'diet', 'protein', 'exercise'],
    'cooking': ['cook', 'recipe', 'food', 'kitchen', 'bake', 'taste', 'dish', 'meal', 'chef'],
    'education': ['learn', 'how', 'explained', 'science', 'history', 'fact', 'study', 'tutorial'],
    'motivation': ['success', 'habit', 'mindset', 'discipline', 'focus', 'goal', 'life', 'routine'],
  };

  static const _hookPrefixes = [
    '🔥 Wait until the end:',
    '⚡ Most people miss this:',
    '🚀 You need to see this:',
    '💡 Quick breakdown:',
    '👀 Watch what happens next:',
  ];

  // — KEYWORD EXTRACTION & NICHE DETECTION —
  List<String> extractKeywords({
    required String title,
    String description = '',
    List<String> tags = const [],
    String transcriptSnippet = '',
  }) {
    final scores = <String, double>{};

    void addTokens(String text, double weight) {
      final words = text
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3 && !_stopWords.contains(w) && !RegExp(r'^\d+$').hasMatch(w))
          .toList();

      for (var i = 0; i < words.length; i++) {
        final w = words[i];
        scores[w] = (scores[w] ?? 0) + weight;
        if (i + 1 < words.length) {
          final bigram = '$w ${words[i + 1]}';
          scores[bigram] = (scores[bigram] ?? 0) + weight * 1.15;
        }
      }
    }

    addTokens(title, 5.0);
    addTokens(tags.join(' '), 4.0);
    addTokens(transcriptSnippet, 2.5);
    addTokens(description.length > 600 ? description.substring(0, 600) : description, 1.5);

    final entries = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(12).map((e) => e.key).toList();
  }

  String detectNiche(String text) {
    final lower = text.toLowerCase();
    var bestNiche = 'entertainment';
    var bestHits = 0;
    for (final entry in _nicheKeywords.entries) {
      final hits = entry.value.where((w) => lower.contains(w)).length;
      if (hits > bestHits) {
        bestHits = hits;
        bestNiche = entry.key;
      }
    }
    return bestNiche;
  }

  // — YOUTUBE AUTOCOMPLETE TRENDING QUERIES —
  Future<List<String>> fetchYouTubeTrendingSuggestions(String query) async {
    try {
      final uri = Uri.parse(
        'https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${Uri.encodeComponent(query)}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return [];
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.length > 1 && decoded[1] is List) {
        return (decoded[1] as List).take(6).map((e) => e.toString()).toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  String? _toHashtag(String phrase) {
    final parts = phrase
        .replaceAll(RegExp(r'[^a-zA-Z0-9\s]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(3)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .toList();
    if (parts.isEmpty) return null;
    final tag = '#${parts.join()}';
    return tag.length >= 3 ? tag : null;
  }

  // — FULL SHORTS METADATA BUILDER —
  Future<ShortSeo> generateTrendyMetadata({
    required String sourceTitle,
    String sourceDescription = '',
    List<String> sourceTags = const [],
    String sourceUrl = '',
    String transcriptSnippet = '',
    int clipIndex = 1,
    int durationSec = 35,
    String customTopic = '',
  }) async {
    final combined = '$customTopic $sourceTitle ${sourceTags.join(' ')} $transcriptSnippet';
    final keywords = extractKeywords(
      title: '$customTopic $sourceTitle',
      description: sourceDescription,
      tags: sourceTags,
      transcriptSnippet: transcriptSnippet,
    );
    final niche = detectNiche(combined);

    final seeds = <String>[
      if (customTopic.trim().isNotEmpty) customTopic.trim(),
      ...keywords.where((k) => !k.contains(' ')).take(2),
    ].take(2).toList();

    final suggestBatches = await Future.wait(seeds.map(fetchYouTubeTrendingSuggestions));
    final liveSuggestions = suggestBatches.expand((x) => x).toSet().toList();

    final hashtagSet = <String>{'#Shorts', '#YouTubeShorts', '#Trending', '#ViralShorts'};
    for (final s in liveSuggestions.take(5)) {
      final t = _toHashtag(s);
      if (t != null) hashtagSet.add(t);
    }
    for (final t in _nicheHashtags[niche] ?? const <String>[]) {
      hashtagSet.add(t);
    }
    for (final k in keywords.take(5)) {
      final t = _toHashtag(k);
      if (t != null) hashtagSet.add(t);
    }
    final hashtags = hashtagSet.take(15).toList();

    final cleanTitle = sourceTitle
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final shortBase = cleanTitle.length > 62 ? '${cleanTitle.substring(0, 59)}...' : cleanTitle;
    var title = '$shortBase (Part $clipIndex) #Shorts';
    if (title.length > 100) title = title.substring(0, 100);

    final hook = _hookPrefixes[(clipIndex - 1) % _hookPrefixes.length];
    final snippetLine = transcriptSnippet.isNotEmpty
        ? '"${transcriptSnippet.length > 140 ? '${transcriptSnippet.substring(0, 140)}...' : transcriptSnippet}"'
        : 'Highlight clip (${durationSec}s) from $cleanTitle.';

    final lines = <String>[
      '$hook $cleanTitle',
      '',
      snippetLine,
      if (liveSuggestions.isNotEmpty)
        '\n🔍 Trending Topics: ${liveSuggestions.take(4).join(' • ')}',
      '',
      '💬 Drop your thoughts in the comments!',
      '👍 Like & Subscribe for daily high-value Shorts!',
      if (sourceUrl.isNotEmpty) '\n🎬 Full Video: $sourceUrl',
      '',
      hashtags.join(' '),
    ];

    final tagCandidates = <String>{
      'shorts',
      'youtube shorts',
      'trending',
      'viral',
      niche,
      ...liveSuggestions.map((e) => e.toLowerCase()),
      ...keywords.map((e) => e.toLowerCase()),
      ...sourceTags.map((e) => e.toLowerCase()),
    };

    final uniqueTags = <String>[];
    var charBudget = 0;
    for (final t in tagCandidates) {
      final trimmed = t.trim();
      if (trimmed.length < 2) continue;
      if (charBudget + trimmed.length + 2 > 460) break;
      uniqueTags.add(trimmed);
      charBudget += trimmed.length + 2;
    }

    return ShortSeo(
      title: title,
      description: lines.join('\n').trim(),
      hashtags: hashtags,
      tags: uniqueTags,
      niche: niche,
      liveTrendingQueries: liveSuggestions,
    );
  }
}
