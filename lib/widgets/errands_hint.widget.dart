import 'dart:async';

import 'package:flutter/material.dart';

class ErrandsHint extends StatelessWidget {
  const ErrandsHint({
    required this.focusNode,
    required this.controller,
    super.key,
  });

  final FocusNode focusNode;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([focusNode, controller]),
      builder: (context, _) => !focusNode.hasFocus && controller.text.isEmpty
          ? const _RotatingExample()
          : const Text('What to do?', maxLines: 1),
    );
  }
}

class _RotatingExample extends StatefulWidget {
  const _RotatingExample();

  @override
  State<_RotatingExample> createState() => _RotatingExampleState();
}

class _RotatingExampleState extends State<_RotatingExample> {
  static const _examples = [
    'Pakidala po ng electric fan ko ang init dito',
    'Pakihatid ng mga damit wala na po masuot',
    'Pakihatid po ng mga tupperware kay mama',
    'Pakikuha ng mga gamit ko sa bahay ng ex ko',
    'Pakidala ng mga planggana maglalaba na ako',
  ];
  static const _interval = Duration(seconds: 5);
  static const _keystroke = Duration(milliseconds: 75);

  Timer? _timer;
  int _index = 0;
  int _visible = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _timer = null;
      _visible = _examples[_index].length;
    } else if (_timer == null) {
      _scheduleNext();
    }
  }

  void _scheduleNext() {
    final complete = _visible == _examples[_index].length;
    // Pause on the full example without ticking until the next five-second cycle.
    final delay =
        complete ? _interval - _keystroke * (_visible - 1) : _keystroke;
    _timer = Timer(delay, () {
      setState(() {
        if (complete) {
          _index = (_index + 1) % _examples.length;
          _visible = 1;
        } else {
          _visible++;
        }
      });
      _scheduleNext();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final example = _examples[_index];
    return Stack(
      alignment: AlignmentDirectional.topStart,
      children: [
        // Reserve the wrapped lines once so the field stays still while typing.
        const _ExampleSpace(),
        Text(example.substring(0, _visible), semanticsLabel: example),
      ],
    );
  }
}

class _ExampleSpace extends StatelessWidget {
  const _ExampleSpace();

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return Opacity(
      opacity: 0,
      child: Stack(
        children: [
          for (final example in _RotatingExampleState._examples)
            RichText(
              text: TextSpan(text: example, style: style),
              textScaler: MediaQuery.textScalerOf(context),
            ),
        ],
      ),
    );
  }
}
