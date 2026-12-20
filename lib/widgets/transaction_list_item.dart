// ignore_for_file: depend_on_referenced_packages

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pwa/models/load_transaction.model.dart';
import 'package:pwa/utils/booking_text.dart';
import 'package:pwa/utils/functions.dart';
import 'package:pwa/utils/load_text.dart';

class TransactionListItem extends StatelessWidget {
  factory TransactionListItem({
    required LoadTransaction transaction,
    Key? key,
  }) {
    final isCredit = isBool(transaction.isCredit);
    final reason = _note(transaction.reason);
    final activity = _bookingActivity(reason);
    return TransactionListItem._(
      key: key,
      type: activity?.$1 ?? (isCredit ? 'Credit' : 'Debit'),
      amount: transaction.amount ?? 0,
      isCredit: isCredit,
      note: activity?.$2 ?? _loadNote(reason) ?? '—',
      createdAt: transaction.createdAt,
      status: _statusLabel(transaction.status),
      textColor: const Color(0xFF09244B),
    );
  }

  factory TransactionListItem.markup(Map<String, dynamic> transaction) {
    final isCredit = isBool(transaction['is_credit']);
    final direction = isCredit ? 'Credit' : 'Debit';
    final role = transaction['recorded_role'];
    final entryType = transaction['type'];
    final pendingCorrection = entryType == 'pending_correction';
    final DateTime? transactionDate =
        parseDateTime(transaction['transaction_date'], 'transaction_date') ??
            parseDateTime(transaction['created_at'], 'created_at');
    final originalNote = _note(transaction['note'] as String?);
    final activity = _bookingActivity(originalNote);
    final type = switch (entryType) {
      'pending_correction' || 'refunded' => 'Correction',
      'claimed' => 'Claim',
      _ when activity?.$1 == 'Partner Markup' => 'Partner Markup',
      _ when transaction['order_id'] != null => 'Booking $direction',
      'deducted' => 'Deduction',
      _ when role == 'system' => 'System $direction',
      _ when role != null && role != '' => 'Manual $direction',
      _ => direction,
    };
    final orderId = transaction['order_id'];
    final stillInWallet = pendingCorrection && transaction['payment_mode'] == 'load';
    return TransactionListItem._(
      type: type,
      amount: (transaction['amount'] as num?)?.toDouble() ?? 0,
      isCredit: isCredit,
      bookingReference: orderId == null
          ? null
          : 'Booking $orderId${stillInWallet ? " · Still in Wallet" : ""}',
      createdAt: transactionDate?.toLocal(),
      status: _statusLabel(
        transaction['status'] as String? ??
            (pendingCorrection ? 'pending' : null),
      ),
      textColor: const Color(0xFF030744),
    );
  }

  const TransactionListItem._({
    super.key,
    required this.type,
    required this.amount,
    required this.isCredit,
    this.note,
    this.bookingReference,
    required this.createdAt,
    required this.textColor,
    this.status,
  });

  final String type;
  final double amount;
  final bool isCredit;
  final String? note;
  final String? bookingReference;
  final DateTime? createdAt;
  final Color textColor;
  final String? status;

  static String? _statusLabel(String? status) {
    final value = status?.trim().toLowerCase();
    if (value == null || value.isEmpty || value == 'successful') return null;
    return capitalizeWords(value);
  }

  static String? _note(String? text) {
    final value = text?.trim();
    return value == null || value.isEmpty || value.toLowerCase() == 'null'
        ? null
        : formatLoadText(formatBookingReferences(value));
  }

  static (String, String)? _bookingActivity(String? reason) {
    final match = RegExp(
      r'^(Partner Markup|(?:Load|Markup) Correction) for (Booking \d+)$',
      caseSensitive: false,
    ).firstMatch(reason?.trim() ?? '');
    if (match == null) return null;

    final type = match.group(1)?.toLowerCase() == 'partner markup'
        ? 'Partner Markup'
        : 'Correction';
    return (type, match.group(2)!);
  }

  static String? _loadNote(String? note) {
    if (note == null) return null;

    final normalized = note.toLowerCase();
    if (normalized.contains('wallet transfer')) return 'Pasa Load';
    if (normalized == 'new booking' || normalized == 'booking (-)') {
      return 'Booking';
    }

    return note.replaceFirst(
        RegExp(r'^New Booking (?=\d)', caseSensitive: false), 'Booking ');
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(height: 1, fontSize: 14, color: textColor);
    final date = createdAt;
    final detail = bookingReference ?? _note(note);
    final transactionStatus = status;
    final sign = isCredit ? '+' : '-';
    final wholeAmount = amount.abs().toStringAsFixed(0);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: textColor.withValues(alpha: 0.15)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(type, style: textStyle)),
              const SizedBox(width: 16),
              Text.rich(
                TextSpan(
                  style: textStyle,
                  children: [
                    if (transactionStatus != null)
                      TextSpan(text: '$transactionStatus '),
                    TextSpan(
                      text: '$sign₱$wholeAmount',
                      style: textStyle.copyWith(
                        color: isCredit ? Colors.green : Colors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (detail != null || date != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (detail != null)
                  Expanded(child: Text(detail, style: textStyle)),
                if (detail != null && date != null) const SizedBox(width: 16),
                if (date != null)
                  Text(DateFormat('MM/dd/yyyy - h:mm a').format(date),
                      style: textStyle),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
