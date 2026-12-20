import 'package:pwa/utils/booking_text.dart';
import 'package:pwa/models/load_transaction.model.dart';
import 'package:pwa/widgets/transaction_list_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/requests/load.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/view_models/load.vm.dart';
import 'package:pwa/views/load.view.dart';
import 'package:stacked/stacked.dart';

class _PartnerMarkupRequest extends LoadRequest {
  int markupRefreshes = 0;
  List<Map<String, dynamic>> entries = [
    {
      'amount': 30,
      'is_credit': true,
      'payment_mode': 'cash',
      'type': 'earned',
      'order_id': 7002,
      'note': 'Booking #7002',
      'name': 'Driver Name',
    },
    {
      'amount': 30,
      'is_credit': false,
      'payment_mode': 'cash',
      'type': 'refunded',
      'order_id': 7002,
      'note': 'Markup Correction for Booking #7002',
    },
    {
      'amount': 15,
      'is_credit': true,
      'payment_mode': 'cash',
      'type': 'pending_correction',
      'status': 'pending',
      'order_id': 7003,
    },
    {
      'amount': 20,
      'is_credit': true,
      'payment_mode': 'load',
      'type': 'earned',
      'recorded_role': 'system',
      'note': 'Adjustment',
    },
  ];

  @override
  Future<Map<String, dynamic>> bookingMarkup({
    int page = 1,
    int? perPage,
    String? paymentMode,
  }) async {
    markupRefreshes++;
    return {
      'partner': {'claimable_amount': 0, 'claimed_amount': 960},
      'entries': entries
          .where((entry) => entry['payment_mode'] == paymentMode)
          .toList(),
    };
  }
}

void main() {
  test('legacy payment labels use Buy Load only in load history', () {
    for (final reason in ['Top-up', 'TOP_UP', 'Wallet Top up', 'topup']) {
      expect(
          TransactionListItem(transaction: LoadTransaction(reason: reason))
              .note,
          'Buy Load');
      expect(TransactionListItem.markup({'note': reason}).note, isNull);
    }
    expect(TransactionListItem.markup(const {'note': 'Top-up via GCash'}).note,
        isNull);
    expect(formatBookingNotification('Top Up: ₱100'), 'Buy Load: ₱100');
    expect(
        formatBookingNotification('Please top up your wallet or select Cash.'),
        'Please buy load or select Cash.');
    expect(formatBookingNotification('https://example.com/top-up'),
        'https://example.com/top-up');
  });

  test('booking references preserve other numbers and hashtags', () {
    expect(formatBookingNotification('Ride Booking #123 at House #45'),
        'booking 123 at House #45');
    expect(formatBookingReferences('Booking ID: #007, Booking#89 #promo'),
        'Booking ID: 007, Booking 89 #promo');
    expect(formatBookingReferences('Booking 123'), 'Booking 123');
    expect(
        TransactionListItem(
                transaction: LoadTransaction(reason: 'New Booking #123'))
            .note,
        'Booking 123');
  });

  testWidgets('markup hides notes and keeps structured booking references',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TransactionListItem.markup(const {
              'note': 'Private adjustment',
              'amount': 10,
            }),
            TransactionListItem.markup(const {
              'note': 'Booking #9999',
              'order_id': 7002,
              'amount': 20,
            }),
          ],
        ),
      ),
    ));

    expect(find.textContaining('Private adjustment'), findsNothing);
    expect(find.textContaining('9999'), findsNothing);
    expect(find.text('—'), findsNothing);
    expect(find.text('Booking 7002'), findsOneWidget);
  });

  testWidgets('markup displays the transaction date and supports older entries',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TransactionListItem.markup(const {
              'amount': 30,
              'transaction_date': '2026-12-05T12:30:00',
              'created_at': '2026-12-06T08:00:00',
              'recorded_at': '2026-12-06T11:00:00',
            }),
            TransactionListItem.markup(const {
              'amount': 20,
              'created_at': '2026-12-04T09:15:00',
              'recorded_at': '2026-12-06T11:00:00',
            }),
          ],
        ),
      ),
    ));

    expect(find.text('12/05/2026 - 12:30 PM'), findsOneWidget);
    expect(find.text('12/04/2026 - 9:15 AM'), findsOneWidget);
    expect(find.text('12/06/2026 - 11:00 AM'), findsNothing);
  });

  testWidgets('load cards display direction and only show non-success status',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TransactionListItem(
              transaction: LoadTransaction(
                amount: 100,
                isCredit: 0,
                status: 'successful',
                reason: 'Booking (-)',
                createdAt: DateTime(2026, 12, 6, 7, 25),
              ),
            ),
            TransactionListItem(
              transaction: LoadTransaction(
                amount: 250,
                isCredit: 1,
                status: 'pending',
                reason: 'Top up',
              ),
            ),
            TransactionListItem(
              transaction: LoadTransaction(
                amount: 50,
                isCredit: 1,
                status: 'successful',
                reason: 'Load Correction for Booking #7002',
                createdAt: DateTime(2026, 12, 6, 7, 33),
              ),
            ),
            TransactionListItem(
              transaction: LoadTransaction(
                amount: 50,
                isCredit: 0,
                status: 'successful',
                reason: 'Partner Markup for Booking #7004',
                createdAt: DateTime(2026, 12, 6, 7, 30),
              ),
            ),
          ],
        ),
      ),
    ));

    expect(find.text('Debit'), findsOneWidget);
    expect(find.text('-₱100'), findsOneWidget);
    expect(find.text('Booking'), findsOneWidget);
    expect(find.text('12/06/2026 - 7:25 AM'), findsOneWidget);
    expect(find.text('Credit'), findsOneWidget);
    expect(find.text('Pending +₱250'), findsOneWidget);
    expect(find.text('Buy Load'), findsOneWidget);
    expect(find.text('Correction'), findsOneWidget);
    expect(find.text('+₱50'), findsOneWidget);
    expect(find.text('Booking 7002'), findsOneWidget);
    expect(find.text('12/06/2026 - 7:33 AM'), findsOneWidget);
    expect(find.text('Partner Markup'), findsOneWidget);
    expect(find.text('-₱50'), findsOneWidget);
    expect(find.text('Booking 7004'), findsOneWidget);
    expect(find.text('12/06/2026 - 7:30 AM'), findsOneWidget);
    expect(find.textContaining('Partner Markup for Booking'), findsNothing);
  });

  testWidgets('partner sees the all-time claim and history at zero claimable', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: LoadView()));
    final builder = tester.widget<ViewModelBuilder<LoadViewModel>>(
      find.byType(ViewModelBuilder<LoadViewModel>),
    );
    final vm = builder.viewModelBuilder();
    final previousUser = AuthService.currentUser;
    addTearDown(() => AuthService.currentUser = previousUser);
    AuthService.currentUser = User.fromJson({'id': 1, 'is_provider': true});
    vm.loadRequest = _PartnerMarkupRequest();
    await vm.refreshPartnerMarkupHistory();
    await tester.pumpAndSettle();

    expect(find.text('Claimable'), findsOneWidget);
    expect(find.text('₱0.00'), findsOneWidget);
    expect(find.text('Claimed'), findsOneWidget);
    expect(find.text('₱960.00'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Claimable')).style,
      tester.widget<Text>(find.text('Claimed')).style,
    );

    await tester.tap(find.text('Markup History'));
    await tester.pumpAndSettle();
    expect(find.text('+₱30'), findsOneWidget);
    expect(find.text('-₱30'), findsOneWidget);
    expect(find.text('+₱20'), findsNothing);
    expect(find.text('Booking Credit'), findsOneWidget);
    expect(find.text('Correction'), findsNWidgets(2));
    expect(find.text('Pending +₱15'), findsOneWidget);
    expect(find.text('Booking 7003'), findsOneWidget);
    expect(find.text('Booking 7002'), findsNWidgets(2));
    expect(find.textContaining('· Cash'), findsNothing);
    expect(find.textContaining('· Load'), findsNothing);
    expect(find.textContaining('Markup Correction for'), findsNothing);
    expect(find.text('Driver Name'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('pulling down refreshes empty and short markup histories', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: LoadView()));
    final vm = tester
        .widget<ViewModelBuilder<LoadViewModel>>(
          find.byType(ViewModelBuilder<LoadViewModel>),
        )
        .viewModelBuilder();
    final previousUser = AuthService.currentUser;
    addTearDown(() => AuthService.currentUser = previousUser);
    AuthService.currentUser = User.fromJson({'id': 1, 'is_provider': true});
    final request = _PartnerMarkupRequest()..entries = [];
    vm.loadRequest = request;
    await vm.refreshPartnerMarkupHistory();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Markup History'));
    await tester.pumpAndSettle();

    expect(find.text('Your markup history will appear here'), findsOneWidget);

    final scrollable = find.descendant(
      of: find.byType(RefreshIndicator),
      matching: find.byType(Scrollable),
    );
    request.entries = [
      {'amount': 20, 'is_credit': true, 'payment_mode': 'cash'},
    ];
    await tester.drag(scrollable, const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(find.text('+₱20'), findsOneWidget);
    expect(request.markupRefreshes, 2);

    request.entries = [
      {'amount': 50, 'is_credit': true, 'payment_mode': 'cash'},
    ];
    await tester.drag(scrollable, const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(find.text('+₱50'), findsOneWidget);
    expect(find.text('+₱20'), findsNothing);
    expect(request.markupRefreshes, 3);
  });
}
