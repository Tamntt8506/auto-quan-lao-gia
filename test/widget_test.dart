
import 'package:flutter_test/flutter_test.dart';
import 'package:auto_quan/main.dart';

void main() {
  testWidgets('Auto Quan app loads', (WidgetTester tester) async {
    await tester.pumpWidget(const AutoQuanApp());

    expect(find.text('AUTO QUAN LÃO GIA'), findsOneWidget);
    expect(find.text('DANH SÁCH NHIỆM VỤ'), findsOneWidget);

