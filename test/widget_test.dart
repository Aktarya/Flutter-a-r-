import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_ar_test/main.dart';

void main() {
  testWidgets('CommandDeckApp renders home screen', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const CommandDeckApp());
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Komut Paneli'), findsOneWidget);
    expect(find.text('Yeni Komut'), findsOneWidget);
  });
}
