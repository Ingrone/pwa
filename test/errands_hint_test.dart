import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/widgets/errands_hint.widget.dart';

void main() {
  testWidgets('Errands examples rotate only while unfocused and empty',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final focus = FocusNode();
    final controller = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TextField(
          controller: controller,
          minLines: 1,
          maxLines: 3,
          focusNode: focus,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.trip_origin),
            hint: ErrandsHint(focusNode: focus, controller: controller),
          ),
        ),
      ),
    ));
    final field = find.byType(TextField);
    final height = tester.getSize(field).height;
    final left = tester.getTopLeft(find.byType(EditableText)).dx;
    expect(tester.getTopLeft(find.text('P')).dx, closeTo(left, 0.5));
    await tester.pump(const Duration(milliseconds: 225));
    expect(tester.getTopLeft(find.text('Paki')).dx, closeTo(left, 0.5));
    await tester.pump(const Duration(milliseconds: 4774));
    expect(find.text('Pakidala po ng electric fan ko ang init dito'),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.getTopLeft(find.text('P')).dx, closeTo(left, 0.5));
    for (final example in [
      'Pakihatid ng mga damit wala na po masuot',
      'Pakihatid po ng mga tupperware kay mama',
      'Pakikuha ng mga gamit ko sa bahay ng ex ko',
      'Pakidala ng mga planggana maglalaba na ako',
    ]) {
      await tester.pump(const Duration(seconds: 4));
      final hint = tester.widget<Text>(find.text(example));
      expect(hint.maxLines, 1);
      expect(hint.softWrap, isFalse);
      expect(tester.getSize(field).height, height);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(tester.getSize(field).height, height);
    expect(controller.text, isEmpty);

    await tester.tap(field);
    await tester.pump();
    expect(find.text('What to do?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('What to do?'), findsOneWidget);
    await tester.enterText(field, 'My own instruction');
    focus.unfocus();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(controller.text, 'My own instruction');
    expect(find.textContaining('Paki'), findsNothing);
    controller.clear();
    await tester.pump();
    expect(tester.getTopLeft(find.text('P')).dx, closeTo(left, 0.5));
    await tester.pump(const Duration(milliseconds: 75));
    expect(find.text('Pa'), findsOneWidget);
    await tester.tap(field);
    await tester.pump();
    expect(find.text('What to do?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
