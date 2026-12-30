import 'package:flutter_test/flutter_test.dart';
import 'package:mflix_flutter/main.dart';

void main() {
  testWidgets('MFlixApp renders cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const MFlixApp());
    expect(find.byType(MFlixApp), findsOneWidget);
  });
}
