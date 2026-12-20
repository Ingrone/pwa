import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/utils/order_status_style.dart';

void main() {
  const blue = Color(0xFF007BFF);
  for (final (status, icon, color) in [
    ('pending', Icons.pending, blue),
    ('waiting', Icons.pending, blue),
    ('preparing', Icons.outbound, blue),
    ('ready', Icons.outbound, blue),
    ('ongoing', Icons.outbound, Colors.orange),
    ('enroute', Icons.outbound, Colors.orange),
    ('delivered', Icons.check_circle, Colors.green),
    ('completed', Icons.check_circle, Colors.green),
    ('successful', Icons.check_circle, Colors.green),
    ('cancelled', Icons.cancel, Colors.red),
    ('failed', Icons.error, Colors.red),
  ]) {
    test('booking details icon for $status', () {
      final result = bookingDetailsStatusIcon(status);
      expect(result.icon, icon);
      expect(result.color, color);
    });
  }
}
