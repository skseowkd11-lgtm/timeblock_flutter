import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:timeblock/main.dart';

void main() {
  testWidgets('TimeBlock 앱이 시간표 화면으로 시작한다', (WidgetTester tester) async {
    await tester.pumpWidget(const TimeBlockApp());
    // 저장소 초기화(SQLite 를 쓸 수 없는 테스트 환경에서는 메모리로 동작)가 끝나길 기다려요.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('이번 주 시간표'), findsOneWidget);

    // 1분 주기 타이머가 남지 않도록 위젯 트리를 정리
    await tester.pumpWidget(const SizedBox());
  });
}
