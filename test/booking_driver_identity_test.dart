import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/driver.model.dart';
import 'package:pwa/models/vehicle.model.dart';
import 'package:pwa/widgets/booking_driver_identity.dart';

void main() {
  testWidgets('vehicle details start below the driver name', (tester) async {
    final driver = Driver(
      name: 'jing bacosa',
      franchiseNumber: '0336',
      licenseNumber: 'd123456789',
      vehicle: Vehicle(
        id: 1,
        carModel: 'FEDJILYN',
        color: 'WHITE',
        plateNumber: null,
        carMake: null,
        vehicleType: null,
      ),
    );
    for (final width in [160.0, 600.0]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(width: width, child: BookingDriverIdentity(driver)),
        ),
      ));
      expect(
        find.text('Jing Bacosa\nFedjilyn (White) | 0336 | D123456789',
            findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });
}
