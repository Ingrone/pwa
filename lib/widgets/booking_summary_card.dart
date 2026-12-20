import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/service_option.dart';
import 'package:pwa/utils/functions.dart';
import 'package:pwa/utils/order_status_style.dart';
import 'package:pwa/widgets/errands_note_preview.dart';

class BookingStatusChip extends StatelessWidget {
  const BookingStatusChip(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final color = orderStatusTextColor(
      order.status,
      reason: order.reason,
    );
    final backgroundColor = orderStatusBackgroundColor(
      order.status,
      reason: order.reason,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        orderStatusLabel(
          order.status,
          hasAssignedDriver: order.hasAssignedDriver,
          reason: order.reason,
        ),
        style: TextStyle(
          height: 1,
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: color,
        ),
      ),
    );
  }
}

class BookingSummaryCard extends StatelessWidget {
  const BookingSummaryCard({
    super.key,
    required this.order,
    required this.fareText,
    this.showReceiptHeader = false,
    this.map,
    this.routeActions,
    this.reviewMode = false,
  });

  final Order order;
  final String fareText;
  final bool showReceiptHeader;
  final Widget? map;
  final Widget? routeActions;
  final bool reviewMode;

  String _orderDateLabel() {
    final createdAt = order.createdAt;
    if (createdAt == null) {
      return "Date unavailable";
    }
    return "${DateFormat("MMM d, y").format(createdAt)} • ${DateFormat("h:mm a").format(createdAt)}";
  }

  @override
  Widget build(BuildContext context) {
    final sourceLabel = order.bookingSourceLabel;
    final service = ServiceOption.fromOrder(order);
    final note = order.note?.trim() ?? '';
    final paymentLabel = order.paymentLabel;
    final paymentDisplayLabel = order.isProviderBooking
        ? "${order.appearsToBeProviderStaffFare ? "Staff" : "Guest"} | $paymentLabel"
        : paymentLabel;
    return Container(
      width: double.infinity.clamp(0, 800),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.all(
          Radius.circular(
            12,
          ),
        ),
        border: Border.all(
          width: 1,
          color: const Color(0xFF030744).withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 16),
          if (showReceiptHeader) ...[
            BookingStatusChip(order),
            const SizedBox(height: 12),
            Text('${order.id ?? "---"}',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF030744))),
            const SizedBox(height: 4),
          ],
          Text(
            _orderDateLabel(),
            style: const TextStyle(
              height: 1.05,
              fontSize: 14,
              color: Color(0xFF030744),
            ),
          ),
          if (map != null) ...[
            const SizedBox(height: 16),
            map!,
          ],
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
            child: Divider(
              height: 1,
              thickness: 1,
              color: const Color(0xFF030744).withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const SizedBox(width: 14),
              bookingDetailsStatusIcon(order.status),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "${service.label} Booking",
                  style: const TextStyle(
                    height: 1,
                    fontSize: 14,
                    color: Color(0xFF030744),
                  ),
                ),
              ),
              Text(
                sourceLabel,
                style: const TextStyle(
                  height: 1,
                  fontSize: 14,
                  color: Color(0xFF030744),
                ),
              ),
              const SizedBox(width: 14),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
            child: Divider(
              height: 1,
              thickness: 1,
              color: const Color(0xFF030744).withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 14),
          if (service == ServiceOption.errands && note.isNotEmpty)
            ErrandsNoteRow(note, key: ValueKey(order.id)),
          Row(
            children: [
              const SizedBox(width: 14),
              const Icon(
                Icons.trip_origin,
                color: Color(0xFF007BFF),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  capitalizeWords(
                    order.taxiOrder?.pickupAddress,
                    alt: "Pickup Address",
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF030744),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(width: 14),
              const Icon(
                Icons.trip_origin,
                color: Colors.red,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  capitalizeWords(
                    order.taxiOrder?.dropoffAddress,
                    alt: "Dropoff Address",
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF030744),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          if (routeActions != null) ...[
            const SizedBox(height: 8),
            routeActions!,
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
            child: Divider(
              height: 1,
              thickness: 1,
              color: const Color(0xFF030744).withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(
            height: 12,
          ),
          if (!reviewMode) ...[
            _SummaryLine(
              icon: Container(
                width: 21,
                height: 21,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.green, width: 2),
                  shape: BoxShape.circle,
                ),
                child: const Text('₱',
                    style: TextStyle(
                      height: 1,
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    )),
              ),
              label: 'Total Fare',
              value: '₱$fareText',
            ),
            const SizedBox(height: 8),
          ],
          _SummaryLine(
            icon: Icon(
              reviewMode ? Icons.location_on : Icons.credit_score_outlined,
              color: Colors.green,
            ),
            label: reviewMode ? 'Distance' : 'Payment Method',
            value: reviewMode
                ? "${order.taxiOrder?.tripDetails?.kmDistance?.toStringAsFixed(0)} km"
                : paymentDisplayLabel,
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final Widget icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Color(0xFF030744));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          SizedBox(width: 24, child: Center(child: icon)),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(label, style: style),
                Text(value, style: style),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
