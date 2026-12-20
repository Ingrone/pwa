import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/views/details.view.dart';

void main() {
  testWidgets('booking assistance opens the report dialog', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: BookingSupportButton()),
    ));
    final button = find.byTooltip('Assistance');
    expect(tester.getSize(button), const Size(44, 44));
    expect(find.text('Need assistance?'), findsNothing);
    await tester.tap(find.byIcon(Icons.headset_mic_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Need assistance?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
