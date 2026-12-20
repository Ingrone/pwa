import 'package:flutter/material.dart';
import 'package:pwa/models/driver.model.dart';
import 'package:pwa/utils/functions.dart';

class BookingDriverIdentity extends StatelessWidget {
  const BookingDriverIdentity(this.driver, {this.textAlign, super.key});

  final Driver? driver;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final vehicle = driver?.vehicle;
    final model = vehicle?.carModel?.trim() ?? '';
    final color = vehicle?.color?.trim() ?? '';
    final franchise = driver?.franchiseNumber?.trim() ?? '';
    final license = driver?.licenseNumber?.trim() ?? '';
    final vehicleInfo = [
      if (model.isNotEmpty) capitalizeWords(model),
      if (color.isNotEmpty) '(${capitalizeWords(color)})',
    ].join(' ');
    final details = [
      if (vehicleInfo.isNotEmpty) vehicleInfo,
      if (franchise.isNotEmpty) franchise,
      if (license.isNotEmpty) license.toUpperCase(),
    ].join(' | ');

    return Text.rich(
      TextSpan(
        text: capitalizeWords(driver?.name?.trim(), alt: 'Driver'),
        style: const TextStyle(fontWeight: FontWeight.bold),
        children: [
          TextSpan(
            text: details.isEmpty ? '' : '\n$details',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
          ),
        ],
      ),
      textAlign: textAlign,
      style: const TextStyle(height: 1.15, color: Color(0xFF030744)),
    );
  }
}
