import 'package:flutter_test/flutter_test.dart';
import 'package:video_creator/main.dart';

void main() {
  testWidgets('ShortsStudioApp renders title', (WidgetTester tester) async {
    await tester.pumpWidget(const ShortsStudioApp());
    expect(find.text('Video Creator — Pure Flutter + SQLite'), findsOneWidget);
  });
}
