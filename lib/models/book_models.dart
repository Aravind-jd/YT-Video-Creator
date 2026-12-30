// — BOOK-TO-VIDEO CHAPTER & PROJECT MODELS —
class BookChapterScene {
  final int chapterNumber;
  final String title;
  final String narration;
  final String visualQuery;
  final int durationSec;
  final String? localClipPath;
  final String? localAudioPath;

  const BookChapterScene({
    required this.chapterNumber,
    required this.title,
    required this.narration,
    required this.visualQuery,
    required this.durationSec,
    this.localClipPath,
    this.localAudioPath,
  });

  BookChapterScene copyWith({
    String? localClipPath,
    String? localAudioPath,
  }) {
    return BookChapterScene(
      chapterNumber: chapterNumber,
      title: title,
      narration: narration,
      visualQuery: visualQuery,
      durationSec: durationSec,
      localClipPath: localClipPath ?? this.localClipPath,
      localAudioPath: localAudioPath ?? this.localAudioPath,
    );
  }
}

class BookVideoPlan {
  final String bookTitle;
  final String author;
  final String style;
  final int targetMinutes;
  final List<BookChapterScene> chapters;

  const BookVideoPlan({
    required this.bookTitle,
    required this.author,
    required this.style,
    required this.targetMinutes,
    required this.chapters,
  });

  int get totalDurationSec =>
      chapters.fold(0, (sum, c) => sum + c.durationSec);
}
