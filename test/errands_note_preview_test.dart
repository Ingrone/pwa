import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/widgets/errands_note_preview.dart';

void main() {
  for (final homeHeight in <double?>[null, 50, 30, 25]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets(
          'origin centers on line one at height $homeHeight and scale $scale',
          (tester) async {
        const note = 'Gate 1\nAsk for Ana\nLeave at reception';
        final icon = find.byIcon(Icons.trip_origin);
        final text = find.byType(Text);
        for (final value in ['Gate 1', note]) {
          await tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Column(children: [
                  ErrandsNoteRow(value, homeRowHeight: homeHeight),
                ]),
              ),
            ),
          ));
          expect(tester.getCenter(icon).dy, tester.getCenter(text).dy);
        }
        final lineHeight = tester.getSize(text).height;
        await tester.tapOnText(find.textRange.ofSubstring('See\u00a0More'));
        await tester.pumpAndSettle();
        expect(tester.getCenter(icon).dy,
            tester.getTopLeft(text).dy + lineHeight / 2);
        expect(
            tester.getTopLeft(icon).dx, lessThan(tester.getTopLeft(text).dx));
        // Tap a glyph in the link rather than the space between its words.
        await tester.tapOnText(find.textRange.ofSubstring('Les'));
        await tester.pumpAndSettle();
        expect(tester.getCenter(icon).dy, tester.getCenter(text).dy);
      });
    }
  }

  testWidgets(
      'Home and details show the full expanded note without an inner scroll',
      (tester) async {
    // Leave room on line three for the inline See Less link.
    const three = 'Gate 1\nGate 2\nEnd';
    final long = List.filled(10, 'Pick up at Gate 1.').join(' ');
    Future<void> expand(String note, {bool home = true}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
              width: 240,
              child: ErrandsNoteRow(note,
                  key: ValueKey((note, home)),
                  homeRowHeight: home ? 30 : null)),
        ),
      ));
      await tester.tapOnText(find.textRange.ofSubstring('See\u00a0More'));
      await tester.pumpAndSettle();
    }

    await expand(three);
    final height = tester.getSize(find.textContaining(three)).height;
    expect(find.byType(SingleChildScrollView), findsNothing);
    for (final home in [true, false]) {
      await expand(long, home: home);
      expect(find.byType(Scrollable), findsNothing);
      final full = find.textContaining(long);
      expect(tester.getSize(full).height, greaterThan(height));
      expect(tester.widget<Text>(full).maxLines, isNull);
      await tester.tapOnText(find.textRange.ofSubstring('See\u00a0Less'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.textContaining('See\u00a0More')).maxLines,
          1);
    }
  });

  for (final height in [30.0]) {
    testWidgets(
        'home instructions match Express top spacing and route gaps at $height',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(height: 50, child: Icon(Icons.place)),
        ),
      ));
      final expressPickup = tester.getCenter(find.byIcon(Icons.place)).dy;
      for (final note in ['Gate 1', 'Gate 1\nAsk for Ana']) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Column(children: [
              ErrandsNoteRow(note, homeRowHeight: height),
              const SizedBox(height: 50, child: Icon(Icons.place)),
              SizedBox(height: height, child: const Icon(Icons.flag)),
            ]),
          ),
        ));
        final instructions =
            tester.getCenter(find.byIcon(Icons.trip_origin)).dy;
        final pickup = tester.getCenter(find.byIcon(Icons.place)).dy;
        final dropoff = tester.getCenter(find.byIcon(Icons.flag)).dy;
        expect(instructions, expressPickup);
        expect(pickup - instructions, dropoff - pickup);
      }
      await tester.tapOnText(find.textRange.ofSubstring('See\u00a0More'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Gate 1\nAsk for Ana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final note in [
    'Pakibigay po sa guard ang parcel pagdating sa gate ng subdivision.',
    'Gate 1\nAsk for Ana.',
  ]) {
    testWidgets('expands and collapses a truncated note: $note',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 210, child: ErrandsNotePreview(note)),
        ),
      ));
      Text preview() => tester.widget<Text>(find.byType(Text).first);
      void checkLink(String label) {
        final span = preview().textSpan! as TextSpan;
        final link = span.children!.last as TextSpan;
        expect(link.text, label);
        expect(link.style?.color, const Color(0xFF007BFF));
        expect(link.recognizer, isNotNull);
      }

      expect(preview().maxLines, 1);
      checkLink('See\u00a0More');
      await tester.tapOnText(find.textRange.ofSubstring('See\u00a0More'));
      await tester.pumpAndSettle();
      expect(preview().textSpan!.toPlainText(), '$note See\u00a0Less');
      checkLink('See\u00a0Less');
      await tester.tapOnText(find.textRange.ofSubstring('See\u00a0Less'));
      await tester.pumpAndSettle();
      expect(preview().maxLines, 1);
      checkLink('See\u00a0More');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('short instructions need no expansion', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ErrandsNotePreview('Gate 1')),
    ));
    expect(find.text('Gate 1'), findsOneWidget);
    expect(find.textContaining('See\u00a0More'), findsNothing);
  });
}
