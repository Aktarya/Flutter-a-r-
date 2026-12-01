import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ar_test/main.dart';

void main() {
  testWidgets('Counter increments smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const TestPipelineApp());
    expect(find.text('0'), findsOneWidget);
    await tester.tap(find.text('Artir'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });
}
