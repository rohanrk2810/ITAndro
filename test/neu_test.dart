import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/widgets/neu.dart';

void main() {
  testWidgets('NeuButton lays out in a plain Row and in Expanded, and taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Row(children: [const Text('Topic'), NeuButton(label: 'Join', onPressed: () => taps++)]),
          Row(children: [Expanded(child: NeuButton(primary: true, label: 'A very long label that must shorten', onPressed: () {}))]),
          const NeuBox(depth: NeuDepth.pressed, child: Text('inset')),
          const SizedBox(width: 200, child: NeuProgress(value: 0.4)),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Join'));
    expect(taps, 1);
  });

  testWidgets('a disabled NeuButton ignores taps', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: NeuButton(label: 'Previous', onPressed: null)))));
    await tester.tap(find.text('Previous'));
    expect(tester.takeException(), isNull);
  });
}
