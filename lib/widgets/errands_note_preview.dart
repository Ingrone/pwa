import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

TextStyle _noteStyle(BuildContext context) =>
    DefaultTextStyle.of(context).style.merge(
        const TextStyle(fontSize: 14, height: 1.3, color: Color(0xFF030744)));

class ErrandsNoteRow extends StatelessWidget {
  const ErrandsNoteRow(this.note, {super.key, this.homeRowHeight});

  final String note;
  final double? homeRowHeight;

  @override
  Widget build(BuildContext context) {
    // Align the first icon with the center of the 50px Express pickup row.
    final rowHeight = homeRowHeight ?? 50.0;
    const iconSize = 24.0;
    final painter = TextPainter(
      text: TextSpan(style: _noteStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final offset = (iconSize - painter.preferredLineHeight) / 2;
    painter.dispose();
    // Center the shorter of the icon and first line against the taller one.
    final preview = Padding(
      padding: EdgeInsets.symmetric(vertical: offset > 0 ? offset : 0),
      child: ErrandsNotePreview(note),
    );
    return Container(
      margin: EdgeInsets.only(top: ((50 - rowHeight) / 2).clamp(0.0, 25.0)),
      constraints: BoxConstraints(minHeight: homeRowHeight ?? 0),
      padding: homeRowHeight != null
          ? const EdgeInsets.symmetric(horizontal: 12)
          : const EdgeInsets.fromLTRB(14, 0, 12, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: offset < 0 ? -offset : 0),
              child: const Icon(Icons.trip_origin,
                  size: iconSize, color: Color(0xFF030744)),
            ),
            const SizedBox(width: 8),
            Expanded(child: preview),
          ],
        ),
      ),
    );
  }
}

class ErrandsNotePreview extends StatefulWidget {
  const ErrandsNotePreview(this.note, {super.key});

  final String note;

  @override
  State<ErrandsNotePreview> createState() => _ErrandsNotePreviewState();
}

class _ErrandsNotePreviewState extends State<ErrandsNotePreview> {
  bool _expanded = false;
  late final _toggle = TapGestureRecognizer()
    ..onTap = () => setState(() => _expanded = !_expanded);

  @override
  void dispose() {
    _toggle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _noteStyle(context);
    return LayoutBuilder(builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: widget.note, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout(maxWidth: constraints.maxWidth);
      try {
        if (!painter.didExceedMaxLines) return Text(widget.note, style: style);

        final link = TextSpan(
          text: _expanded ? 'See\u00a0Less' : 'See\u00a0More',
          style: const TextStyle(color: Color(0xFF007BFF)),
          recognizer: _toggle,
          mouseCursor: SystemMouseCursors.click,
        );
        TextSpan inline(String text) =>
            TextSpan(style: style, text: '$text ', children: [link]);

        if (_expanded) return Text.rich(inline(widget.note.trimRight()));

        // Fit the ellipsis and link together without cutting an emoji in half.
        final chars =
            widget.note.split(RegExp(r'[\r\n]')).first.characters.toList();
        var low = 0;
        var high = chars.length;
        TextSpan preview(int count) =>
            inline('${chars.take(count).join().trimRight()}…');
        while (low < high) {
          final mid = (low + high + 1) ~/ 2;
          painter.text = preview(mid);
          painter.layout(maxWidth: constraints.maxWidth);
          if (painter.didExceedMaxLines) {
            high = mid - 1;
          } else {
            low = mid;
          }
        }
        final text = Text.rich(preview(low), maxLines: 1, softWrap: false);
        if (low == 0) {
          return Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(fit: BoxFit.scaleDown, child: text));
        }
        return text;
      } finally {
        painter.dispose();
      }
    });
  }
}
