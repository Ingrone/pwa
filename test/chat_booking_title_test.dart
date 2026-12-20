import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/views/chat.view.dart';

void main() {
  testWidgets('chat stacks the ID above the service without a status pill',
      (tester) async {
    for (final (service, address, luggage) in [
      ('Express', 'SM Puerto Princesa', false),
      ('Errand', 'Max Bunny', true),
      ('Eat Out', 'Max Bunny', false),
    ]) {
      final order = Order.fromJson({
        'id': 123456,
        'status': 'preparing',
        'has_luggage': luggage,
        'taxi_order': {'dropoff_address': address},
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            child: ChatBookingTitle(order: order),
          ),
        ),
      ));
      final id = find.text('123456');
      final subtitle = find.text(service);
      final title = tester.widget<Text>(id);
      final label = tester.widget<Text>(subtitle);
      expect(label.style?.fontSize, 14);
      expect(label.style?.fontWeight, FontWeight.normal);
      expect(tester.getTopLeft(subtitle).dx, tester.getTopLeft(id).dx);
      expect(tester.getTopLeft(subtitle).dy,
          greaterThan(tester.getBottomLeft(id).dy));
      expect(title.style?.fontSize, 18);
      expect(title.style?.fontWeight, FontWeight.bold);
      expect(title.style?.color, const Color(0xFF030744));
      expect(find.text('Waiting'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}
