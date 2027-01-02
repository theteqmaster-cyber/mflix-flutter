import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mflix_flutter/models/media_item.dart';
import 'package:mflix_flutter/screens/splash_screen.dart';
import 'package:mflix_flutter/services/radar_service.dart';

void main() {
  testWidgets('SplashScreen renders pure-art scaffold cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SplashScreen(autoNavigate: false)),
    );
    expect(find.byType(SplashScreen), findsOneWidget);
  });

  test('Episode and Movie format runtime minutes accurately', () {
    final ep = Episode(
      id: 1,
      title: 'Test Ep',
      season: 1,
      episode: 1,
      episodeTitle: 'Episode 01',
      runtime: 24,
      fileSize: 150 * 1024 * 1024,
      rating: 8.5,
    );
    expect(ep.formattedDuration, '24m');

    final mov = Movie(
      id: 2,
      title: 'Test Movie',
      runtime: 98,
      fileSize: 1024 * 1024 * 1024,
      type: 'movie',
    );
    expect(mov.formattedDuration, '1h 38m');
  });

  test('RadarService parses mflix QR & bare LAN IP cleanly', () {
    final qr = RadarService.parsePairInput('mflix://pair?h=192.168.0.10&q=abc123');
    expect(qr?['host'], '192.168.0.10');
    expect(qr?['ticket'], 'abc123');

    final ip = RadarService.parsePairInput('10.42.0.1');
    expect(ip?['host'], '10.42.0.1');
  });
}
