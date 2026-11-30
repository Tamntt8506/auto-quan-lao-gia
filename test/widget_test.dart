import 'package:auto_quan/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Auto Quan opens the executor', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    expect(find.text('AUTO QUAN LÃO GIA'), findsOneWidget);
    await tester.tap(find.text('CHẾ ĐỘ THỰC THI'));
    await tester.pumpAndSettle();

    expect(find.text('CÀI ĐẶT TRỢ NĂNG'), findsOneWidget);
  });
}
