import 'package:flutter_test/flutter_test.dart';
import 'package:kawlani_player/main.dart';

void main() {
  testWidgets('KawlaniPlayerApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const KawlaniPlayerApp(initialLocked: false));
    expect(find.byType(KawlaniPlayerApp), findsOneWidget);
  });
}
