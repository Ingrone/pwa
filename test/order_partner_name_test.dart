import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/order.model.dart';

void main() {
  test('order keeps the partner brand separate from the passenger name', () {
    final order = Order.fromJson({
      'id': 1,
      'user': {'id': 2, 'name': 'Juan', 'partner_name': 'Palawan Inn'},
    });

    expect(order.user?.name, 'Juan');
    expect(order.user?.partnerName, 'Palawan Inn');
    expect(order.toJson()['user']['partner_name'], 'Palawan Inn');
  });

  test('orders without a brand do not use the passenger name as a brand', () {
    final order = Order.fromJson({
      'id': 1,
      'user': {'id': 2, 'name': 'Juan'},
    });

    expect(order.user?.name, 'Juan');
    expect(order.user?.partnerName, isNull);
  });
}
