import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/driver.model.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/taxi_order.model.dart';
import 'package:pwa/models/vehicle.model.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/widgets/booking_summary_card.dart';

void main() {
  for (final (service, destination, fee) in [
    ('Express', 'City Hall', 0.0),
    ('Eat Out', 'Max Bunny', 0.0),
    ('Errand', 'Max Bunny', 30.0),
  ]) {
    testWidgets('completed Trike ride shows $service on the receipt',
        (tester) async {
      const note = 'Please deliver the parcel to the guard at the front gate.';
      final order = Order(
        id: 123456,
        status: 'delivered',
        total: 150.5,
        createdAt: DateTime(2026, 12, 6, 13, 45),
        paymentMethodId: 1,
        driver: Driver(
            vehicle: Vehicle(
          id: 1,
          color: 'White',
          plateNumber: null,
          carMake: null,
          carModel: 'FEDJILYN',
          vehicleType: VehicleType(name: 'Trike'),
        )),
        note: note,
        taxiOrder: TaxiOrder(
          pickupAddress: 'Airport',
          dropoffAddress: destination,
          luggageFee: fee,
          partnerBookingType: service == 'Errand' ? 'guest' : null,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 240,
              child: BookingSummaryCard(
                order: order,
                showReceiptHeader: true,
                fareText: '150.50',
              ),
            ),
          ),
        ),
      ));
      expect(find.text('$service Booking'), findsOneWidget);
      expect(find.text('Trike Booking'), findsNothing);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('123456'), findsOneWidget);
      expect(find.text('Dec 6, 2026 • 1:45 PM'), findsOneWidget);
      expect(find.text('Via App'), findsOneWidget);
      expect(find.text('₱150.50'), findsOneWidget);
      if (service == 'Errand') {
        expect(find.text('Guest | Cash'), findsOneWidget);
        final origin = find.byIcon(Icons.trip_origin).first;
        expect(tester.widget<Icon>(origin).color, const Color(0xFF030744));
        expect(find.text('Instructions'), findsNothing);
        expect(find.textContaining('Luggage fee'), findsNothing);
        expect(tester.getTopLeft(origin).dy,
            lessThan(tester.getTopLeft(find.text('Airport')).dy));
        await tester.tapOnText(find.textRange.ofSubstring('See\u00a0More'));
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.textContaining(note)).maxLines, isNull);
        await tester.tapOnText(find.textRange.ofSubstring('See\u00a0Less'));
        await tester.pumpAndSettle();
        expect(find.textContaining('See\u00a0More'), findsOneWidget);
      } else {
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('Instructions'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
