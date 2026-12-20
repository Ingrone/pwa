import 'package:pwa/utils/load_text.dart';

final _bookingReference = RegExp(
  r'\b(booking(?:\s+id)?(?:\s*:)?)\s*#\s*(\d+)\b',
  caseSensitive: false,
);

String formatBookingReferences(String text) => text.replaceAllMapped(
      _bookingReference,
      (match) => '${match[1]} ${match[2]}',
    );

String formatBookingNotification(String text) => formatBookingReferences(
      formatLoadText(text.replaceAll(
          RegExp(r'ride booking', caseSensitive: false), 'booking')),
    );
