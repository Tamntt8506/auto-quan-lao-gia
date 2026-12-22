import 'package:auto_quan/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Auto Quan opens directly into executor without remote trap', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    expect(find.text('CHẾ ĐỘ ĐIỀU KHIỂN'), findsNothing);
    expect(find.text('CÀI ĐẶT TRỢ NĂNG'), findsOneWidget);
    expect(find.text('Tính toán'), findsOneWidget);
  });

  testWidgets('Auto Quan rescues stuck remote mode back to executor when no transport', (tester) async {
    SharedPreferences.setMockInitialValues({'auto_quan_mode': 'remote'});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    expect(find.text('Chưa liên kết thiết bị'), findsNothing);
    expect(find.text('CÀI ĐẶT TRỢ NĂNG'), findsOneWidget);
  });
}
