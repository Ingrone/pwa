import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetMaterialApp;
import 'package:pwa/models/address.model.dart';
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
  for (final (action, details, service, destination) in [
    ('Rebook', false, ServiceOption.errands, 'Max Bunny'),
    ('Rebook', true, ServiceOption.errands, 'Market'),
    ('Reverse', false, ServiceOption.eatOut, 'Max Bunny'),
    ('Rebook', true, ServiceOption.express, 'Market'),
    ('Reverse', true, ServiceOption.errands, 'Market'),
  ]) {
    testWidgets('$action from details=$details retains $service',
        (tester) async {
      final home = HomeViewModel();
      addTearDown(home.dispose);
      final order = Order.fromJson({
        'id': 123,
        'status': 'delivered',
        'has_luggage': service == ServiceOption.errands,
        'note': 'Pick up at Gate 1.\nAsk for Ana.',
        'taxi_order': {
          'pickup_address': 'Home',
          'pickup_latitude': 9.7,
          'pickup_longitude': 118.7,
          'dropoff_address': destination,
          'dropoff_latitude': 9.8,
          'dropoff_longitude': 118.8,
        },
      });
      await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final result = navigator.push(MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => Scaffold(
          body: OrderListItem(hvm: home, order: order, onTap: () {}),
        ),
      ));
      await tester.pumpAndSettle();
      if (details) {
        navigator.push(MaterialPageRoute<void>(
          builder: (_) => DetailsView(order: order, hvm: home),
        ));
        await tester.pumpAndSettle();
      }
      final button = find.text(action).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(navigator.canPop(), isFalse);
      final route = (await result)!;
      expect(route['service'], service);
      expect((route['dropoff'] as Address).addressLine,
          action == 'Reverse' ? 'Home' : destination);
      home.selectBookingService(
          service == ServiceOption.errands
              ? ServiceOption.express
              : ServiceOption.errands,
          deferPricing: true);
      if (details || action == 'Reverse') {
        home.selectBookingService(ServiceOption.errands, deferPricing: true);
        home.errandsNoteController.text = 'Previous draft';
      }
      home.selectHistoryService(route['service'],
          rebookNote: route['rebookNote']);
      expect(
          home.errandsNoteController.text,
          action == 'Rebook' && service == ServiceOption.errands
              ? 'Pick up at Gate 1.\nAsk for Ana.'
              : '');
      expect(home.bookingService, service);
      expect(home.isErrandsBooking, service == ServiceOption.errands);
    });
  }

  test('saved service overrides the reversed destination after reload', () {
    for (final (address, value, service) in [
      ('Home', 'eat_out', ServiceOption.eatOut),
      ('Max Bunny', 'express', ServiceOption.express),
    ]) {
      final order = Order.fromJson({
        'taxi_order': {
          'dropoff_address': address,
          'trip_details': {'booking_service': value},
        },
      });
      expect(
          ServiceOption.fromOrder(orderFromJson(orderToJson(order))), service);
    }
  });

  for (final (data, expected) in <(Map<String, dynamic>, String)>[
    ({}, 'Searching'),
    ({'driver_id': 0}, 'Searching'),
    ({'driver_id': '42'}, 'Waiting'),
    (
      {
        'driver': {'id': 42}
      },
      'Waiting'
    ),
  ]) {
    testWidgets('pending $data shows $expected in history and details',
        (tester) async {
      final home = HomeViewModel();
      addTearDown(home.dispose);
      final order = Order.fromJson({'id': 123, 'status': 'pending', ...data});
      for (final page in [
        Scaffold(body: OrderListItem(hvm: home, order: order, onTap: () {})),
        if (order.driver == null) DetailsView(order: order, hvm: home),
      ]) {
        await tester.pumpWidget(MaterialApp(home: page));
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(find.text(expected == 'Waiting' ? 'Searching' : 'Waiting'),
            findsNothing);
      }
    });
  }

  test('chat preserves past assignments and uses the live pending driver', () {
    final order = Order.fromJson({
      'id': 123,
      'status': 'pending',
      'driver_id': 42,
      'statuses': [
        {'id': 1, 'name': 'pending', 'order_driver_id': 0},
        {'id': 2, 'name': 'pending', 'order_driver_id': 23},
        {'id': 3, 'name': 'pending', 'order_driver_id': 0},
      ],
    });
    final restored = Order.fromJson(order.toJson());
    expect(restored.statuses.map(restored.hadDriverAt), [false, true, true]);
  });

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
    expect(find.text('123'), findsOneWidget);
    expect(find.text('Express'), findsOneWidget);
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
    ('Errand', 'Sabie Bakes', true),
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
      final pill = tester.widget<Text>(find.text('231'));
      expect(pill.style?.fontSize, 13);
      expect(pill.style?.fontWeight, FontWeight.normal);
      expect(find.textContaining('Via '), findsNothing);
      expect(tester.widget<Text>(find.text(label)).style?.color,
          const Color(0xFF030744));
      expect(tester.getTopLeft(find.text(label)).dy,
          greaterThan(tester.getBottomLeft(find.text('231')).dy));
      double pillHeight(String text) => tester
          .getSize(find
              .ancestor(
                of: find.text(text),
                matching: find.byType(Container),
              )
              .first)
          .height;
      expect(pillHeight('231'), pillHeight('Failed'));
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

    expect(find.text('123'), findsOneWidget);
    expect(find.text('Express'), findsOneWidget);
    expect(find.text('Rebook'), findsOneWidget);
    expect(find.text('Reverse'), findsOneWidget);
    expect(tester.widget<Text>(find.text('150 Cash')).style?.color,
        const Color(0xFF030744));
    final date = tester.widget<Text>(find.text('Dec 6, 2026 • 1:45 PM'));
    expect(date.maxLines, 1);
    expect(date.softWrap, false);
    expect(date.textAlign, TextAlign.center);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    home.dispose();
  });
}
