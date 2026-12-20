import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/service_option.dart';
import 'package:pwa/views/details.view.dart';
import 'package:pwa/views/history.view.dart';
import 'package:pwa/view_models/history.vm.dart';
import 'package:pwa/view_models/home.vm.dart';
import 'package:pwa/widgets/order_list_item.widget.dart';

class _SampleHistory extends HistoryViewModel {
  @override
  void initialise() {
    orders = [Order(id: 123, status: 'delivered', total: 150)];
  }
}

void main() {
  testWidgets('History survives a collapsed web viewport and recovers',
      (tester) async {
    final home = HomeViewModel();
    addTearDown(home.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: HistoryView(home, createViewModel: _SampleHistory.new),
    ));
    for (final size in const [
      Size(1, 1),
      Size(1, 640),
      Size(400, 1),
      Size(320, 100),
      Size(400, 800),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'Viewport $size');
    }
    expect(find.text('History'), findsOneWidget);
    expect(find.text('123 | Express'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('History recognizes Errands even with a partner drop-off', () {
    for (final metadata in <Map<String, dynamic>>[
      {'has_luggage': true},
      {'has_luggage': '1'},
      {'note': 'Deliver parcel', 'quantity': 1},
      {
        'taxi_order': {'has_luggage': 1}
      },
      {
        'taxi_order': {'luggage_fee': 30}
      },
      {
        'taxi_order': {
          'trip_details': {'luggage_fee': 35}
        }
      },
    ]) {
      final order = Order.fromJson({
        ...metadata,
        'taxi_order': {
          'dropoff_address': 'Max & Bunny SM Branch',
          ...?metadata['taxi_order'] as Map<String, dynamic>?,
        },
      });
      expect(ServiceOption.fromOrder(order), ServiceOption.errands);
      expect(ServiceOption.fromOrder(orderFromJson(orderToJson(order))),
          ServiceOption.errands);
    }
  });

  for (final (label, dropoff, luggage) in [
    ('Express', 'SM Puerto Princesa', false),
    ('Errands', 'Sabie Bakes', true),
    ('Eat Out', 'Max and Bunny SM Branch', false),
    ('Eat Out', 'SABIE BAKES BM Road', false),
  ]) {
    testWidgets(
        'Failed $label ride to $dropoff keeps service and status separate',
        (tester) async {
      final home = HomeViewModel();
      addTearDown(home.dispose);
      final order = Order.fromJson({
        'id': 231,
        'status': 'failed',
        'has_luggage': luggage,
        'taxi_order': {'dropoff_address': dropoff},
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OrderListItem(hvm: home, order: order, onTap: () {}),
        ),
      ));
      final pill = tester.widget<Text>(find.text('231 | $label'));
      expect(pill.style?.fontSize, 12);
      expect(pill.style?.fontWeight, FontWeight.normal);
      expect(find.text(label), findsNothing);
      expect(find.text('Failed'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(
        home: DetailsView(order: order, hvm: home),
      ));
      await tester.pumpAndSettle();
      expect(find.text('$label Booking'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Failed Booking'), findsNothing);
    });
  }

  testWidgets('shows Rebook and a centered single-line history date', (
    tester,
  ) async {
    final home = HomeViewModel();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: OrderListItem(
                hvm: home,
                order: Order(
                  id: 123,
                  status: 'delivered',
                  total: 150,
                  paymentMethodId: 1,
                  createdAt: DateTime(2026, 12, 6, 13, 45),
                ),
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('123 | Express'), findsOneWidget);
    expect(find.text('Rebook'), findsOneWidget);
    expect(find.text('Reverse'), findsOneWidget);
    final date = tester.widget<Text>(find.text('Dec 6, 2026 • 1:45 PM'));
    expect(date.maxLines, 1);
    expect(date.softWrap, false);
    expect(date.textAlign, TextAlign.center);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    home.dispose();
  });
}
