import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pwa/constants/images.dart';
import 'package:pwa/constants/strings.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/models/banner.dart' as promo;
import 'package:pwa/models/coordinates.model.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/utils/data.dart' show versionCode;
import 'package:pwa/view_models/home.vm.dart';
import 'package:pwa/views/services.view.dart';
import 'package:pwa/widgets/button.widget.dart';
import 'package:pwa/widgets/network_image.widget.dart';
import 'package:pwa/widgets/page_indicator.widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const _destinationFill = Color(0xFFEAF1FE);
const _blueDot = Color(0xFF007BFF);

class _RecordingUrlLauncher extends UrlLauncherPlatform {
  final urls = <String>[];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => false;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return true;
  }
}

List<promo.Banner> _promotionsWithArtwork() {
  const photo = 'https://example.invalid/promotion.png';
  return [
    promo.Banner(photo: photo, link: 'ppc-toda.com'),
    promo.Banner(photo: photo, link: 'www.mnb.com/menu'),
    promo.Banner(photo: photo, link: 'https://sbb.com/menu'),
    promo.Banner(photo: 'null', link: 'https://ppc-toda.com'),
  ];
}

Finder _promoImage(String label, {bool visible = true}) {
  final image = find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.image == true &&
        widget.properties.label == label,
  );
  return visible ? image.hitTestable() : image;
}

Future<void> _swipeToNextPromotion(WidgetTester tester) async {
  final carousel = find.byType(CarouselSlider);
  final swipeDistance = tester.getSize(carousel).width / 3;
  await tester.fling(carousel, Offset(-swipeDistance, 0), 1000);
  await tester.pumpAndSettle();
}

Iterable<Color?> _promoDotColors(WidgetTester tester) {
  final dots = find.descendant(
    of: find.byType(PageIndicatorWidget),
    matching: find.byWidgetPredicate(
      (widget) => widget is Container && widget.decoration is BoxDecoration,
    ),
  );
  return tester
      .widgetList<Container>(dots)
      .map((dot) => (dot.decoration as BoxDecoration).color);
}

Finder _imageFill() => find.byWidgetPredicate(
      (widget) => widget is ColoredBox && widget.color == _destinationFill,
    );

void main() {
  test('iOS review mode hides More Services and restores vehicle labels', () {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    final previousSettings = AppStrings.homeSettingsObject;
    final previousBuild = versionCode;
    SharedPreferences.setMockInitialValues({});
    final vm = HomeViewModel();
    addTearDown(() {
      vm.dispose();
      debugDefaultTargetPlatformOverride = previousPlatform;
      AppStrings.homeSettingsObject = previousSettings;
      versionCode = previousBuild;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    versionCode = '71';
    AppStrings.homeSettingsObject = {'disable_ibn': 71};
    expect(vm.canOpenServices, isFalse);
    final vehicle = VehicleType(name: 'tricycle', maxSeat: 4);
    for (final service in ServiceOption.values.where((s) => s.canBook)) {
      expect(vm.homeBookingLabels(vehicle, service),
          (title: 'Tricycle', subtitle: '4 Seater'));
    }
    expect(
        vm.homeBookingLabels(
            VehicleType(name: 'mini cab', maxSeat: 3), ServiceOption.express),
        (title: 'Mini Cab', subtitle: '3 Seater'));
    AppStrings.homeSettingsObject = {'disable_ibn': '70', 'show_ad': false};
    expect(vm.canOpenServices, isTrue);
    for (final service in ServiceOption.values.where((s) => s.canBook)) {
      expect(vm.homeBookingLabels(vehicle, service),
          (title: service.label, subtitle: service.subtitle));
    }
  });

  testWidgets('For You reserves the same rounded image space while loading',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pending = Completer<List<promo.Banner>>();
    await tester.pumpWidget(MaterialApp(
      home: ServicesView(promotions: pending.future),
    ));
    final placeholder = tester.getRect(_imageFill());
    expect(placeholder.size, const Size.square(360));
    final clip =
        find.ancestor(of: _imageFill(), matching: find.byType(ClipRRect));
    expect(
        tester.widget<ClipRRect>(clip).borderRadius, BorderRadius.circular(8));
    expect(
        tester
            .widget<WidgetButton>(find.widgetWithText(WidgetButton, 'Express'))
            .mainColor,
        _destinationFill);
    pending.complete(_promotionsWithArtwork());
    await tester.pumpAndSettle();
    final first = _promoImage('PPC TODA');
    expect(tester.getRect(first), placeholder);
    expect(tester.getRect(find.descendant(of: first, matching: _imageFill())),
        placeholder);
  });

  test('Eat Out matches both words of either partner without changing Errands',
      () {
    for (final name in [
      'Max & Bunny',
      'MAX and Bunny SM',
      'Sabie-Bakes BM Road'
    ]) {
      for (final place in [
        Address(coordinates: Coordinates(9.74, 118.73), addressLine: name),
        Address(coordinates: Coordinates(9.75, 118.74), featureName: name),
      ]) {
        expect(ServiceOption.express.forDropoff(place), ServiceOption.eatOut);
        expect(ServiceOption.eatOut.forDropoff(place), ServiceOption.eatOut);
        expect(ServiceOption.errands.forDropoff(place), ServiceOption.errands);
      }
    }
    for (final name in [
      'Max',
      'Bunny',
      'Sabie',
      'Bakes',
      'Max Bakes',
      'Sabie Bunny',
      'Maxwell Bunny',
      'Sabie Bakeshop'
    ]) {
      final place =
          Address(coordinates: Coordinates(9.74, 118.73), addressLine: name);
      expect(ServiceOption.eatOut.forDropoff(place), ServiceOption.express);
    }
  });

  test('Changing or clearing a restaurant drop-off resets only Eat Out', () {
    final other = Address(coordinates: Coordinates(9.7805, 118.7505));
    for (final dropoff in [other, null]) {
      expect(ServiceOption.eatOut.forDropoff(dropoff), ServiceOption.express);
      expect(ServiceOption.errands.forDropoff(dropoff), ServiceOption.errands);
      expect(ServiceOption.express.forDropoff(dropoff), ServiceOption.express);
    }
  });

  testWidgets('the header help button opens and closes the services guide', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        home: ServicesView(promotions: Future.value(_promotionsWithArtwork())),
      ),
    );
    await tester.pumpAndSettle();

    final back = find.byTooltip('Back');
    final help = find.byTooltip('Services help');
    final backIcon = tester.widget<Icon>(find.descendant(
      of: back,
      matching: find.byIcon(Icons.chevron_left),
    ));
    final helpIcon = tester.widget<Icon>(find.descendant(
      of: help,
      matching: find.byIcon(Icons.help_outline_rounded),
    ));
    expect(helpIcon.color, backIcon.color);
    expect(helpIcon.size, backIcon.size);
    expect(tester.getSize(help), tester.getSize(back));
    expect(tester.getCenter(help).dy, tester.getCenter(back).dy);
    expect(400 - tester.getTopRight(help).dx, tester.getTopLeft(back).dx);

    await tester.tap(help);
    await tester.pumpAndSettle();

    expect(find.text('About Our Services'), findsOneWidget);
    for (final service in ServiceOption.values) {
      final heading = find.text('${service.label}: ${service.subtitle}');
      final spans = (tester.widget<Text>(heading).textSpan! as TextSpan)
          .children!
          .cast<TextSpan>();
      expect(spans[0].style?.fontWeight, FontWeight.w700);
      expect(spans[1].style?.fontWeight, FontWeight.w400);
    }
    expect(find.textContaining('up to 4 passengers'), findsOneWidget);
    expect(find.textContaining('everyday errands'), findsOneWidget);
    expect(
      find.text('Our partners are getting ready to bring you exciting new '
          'experiences. Stay tuned!'),
      findsOneWidget,
    );
    expect(find.textContaining('advance orders'), findsOneWidget);
    expect(find.textContaining('Swipe through For You'), findsNothing);

    final done = find.text('Got it');
    await tester.ensureVisible(done);
    await tester.pumpAndSettle();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.text('About Our Services'), findsNothing);
    expect(find.text('Services'), findsOneWidget);
  });

  testWidgets('services adapt their columns and Express opens the map', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    ServicesSelection? selection;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selection = await Navigator.of(context).push<ServicesSelection>(
                  MaterialPageRoute<ServicesSelection>(
                    builder: (_) => const ServicesView(),
                  ),
                );
              },
              child: const Text('Open services from map'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open services from map'));
    await tester.pumpAndSettle();

    final back = find.byTooltip('Back');
    expect(find.descendant(of: back, matching: find.byIcon(Icons.chevron_left)),
        findsOneWidget);
    expect(find.text('Services'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('For You'), findsNothing);
    expect(find.text('Shared Ride'), findsNothing);
    expect(find.text('City Tour'), findsNothing);

    final serviceTile = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.button == true,
    );
    const services = [
      ('Express', 'Exclusive Ride'),
      ('Errands', 'Pick & Drop'),
      ('Eat Out', 'Ride & Dine'),
      ('Explore', 'Stay Tuned'),
    ];
    final tiles = [
      for (final (label, _) in services)
        find.ancestor(of: find.text(label), matching: serviceTile),
    ];
    expect(serviceTile, findsNWidgets(4));
    for (final (index, (_, subtitle)) in services.indexed) {
      expect(find.descendant(of: tiles[index], matching: find.text(subtitle)),
          findsOneWidget);
    }
    final tileWidths = <double>[];
    for (final (screen, columns) in [
      (const Size(320, 900), 3),
      (const Size(760, 1000), 4),
      (const Size(760, 480), 4),
      (const Size(1440, 900), 4),
      (const Size(320, 640), 4),
      (const Size(360, 800), 4),
      (const Size(430, 932), 4),
      (const Size(880, 1912), 4),
      (const Size(440, 956), 4),
    ]) {
      await tester.binding.setSurfaceSize(screen);
      await tester.pumpAndSettle();

      final offsets = tiles.map(tester.getTopLeft).toList();
      final bodyTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      expect(offsets.first.dy - bodyTop, closeTo(20, 0.01));
      final tileSize = Size.square(tester.getSize(tiles.first).width);
      expect(tiles.map(tester.getSize), everyElement(tileSize));
      for (var start = 0; start < offsets.length; start += columns) {
        final row = offsets.skip(start).take(columns).toList();
        if (start > 0) {
          expect(row.first.dy, greaterThan(offsets[start - 1].dy));
        }
        expect(row.map((offset) => offset.dy), everyElement(row.first.dy));
        for (var column = 1; column < row.length; column++) {
          expect(row[column].dx, greaterThan(row[column - 1].dx));
        }
        expect(row.first.dx, closeTo(20, 0.01));
        if (row.length == columns) {
          expect(
              row.last.dx + tileSize.width, closeTo(screen.width - 20, 0.01));
        }
      }
      tileWidths.add(tileSize.width);
    }
    expect(tileWidths[1], greaterThan(tileWidths[0]));
    expect(tileWidths[1], tileWidths[2]);
    expect(tester.widget<Semantics>(tiles.first).properties.selected, isTrue);
    for (final (index, tile) in tiles.indexed) {
      final button = tester.widget<WidgetButton>(
        find.descendant(of: tile, matching: find.byType(WidgetButton)),
      );
      final decoration =
          (button.child as Container).decoration as BoxDecoration;
      expect(
          decoration.border?.top.color,
          index == 0
              ? _blueDot
              : const Color(0xFF030744).withValues(alpha: 0.15));
    }
    expect(tester.widget<Semantics>(tiles[1]).properties.enabled, isTrue);
    expect(tester.widget<Text>(find.text('Express')).style?.color,
        const Color(0xFF007BFF));
    expect(tester.widget<Text>(find.text('Errands')).style?.color,
        const Color(0xFF030744));

    expect(tester.widget<Semantics>(tiles[2]).properties.enabled, isTrue);
    final explore = tester.widget<WidgetButton>(
      find.widgetWithText(WidgetButton, 'Explore'),
    );
    expect(explore.suppressInteraction, isTrue);
    expect(explore.mouseCursor, SystemMouseCursors.basic);
    expect(tester.widget<Icon>(find.byIcon(ServiceOption.explore.icon)).color,
        Colors.grey);
    for (final text in ['Explore', 'Stay Tuned']) {
      expect(tester.widget<Text>(find.text(text)).style?.color, Colors.grey);
    }
    await tester.binding.setSurfaceSize(const Size(320, 640));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    final exploreNotice = find.text(
      'Our partners are getting ready to bring you exciting new experiences. '
      'Stay tuned!',
    );
    expect(exploreNotice, findsOneWidget);
    expect(find.text('More to Explore'), findsOneWidget);
    expect(find.byIcon(ServiceOption.explore.icon), findsNWidgets(2));
    expect(find.byType(Chip), findsNothing);
    expect(find.textContaining('browse and book'), findsNothing);
    await tester.tap(find.text('Got It'));
    await tester.pumpAndSettle();
    expect(exploreNotice, findsNothing);
    expect(selection, isNull);
    expect(find.text('Services'), findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('Open services from map'), findsOneWidget);

    await tester.tap(find.text('Open services from map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Express'));
    await tester.pumpAndSettle();

    expect(selection?.service, ServiceOption.express);
    expect(selection?.service?.label, 'Express');
    expect(selection?.service?.subtitle, 'Exclusive Ride');
    expect(selection?.dropoff, isNull);
    expect(find.text('Open services from map'), findsOneWidget);

    await tester.tap(find.text('Open services from map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Errands'));
    await tester.pumpAndSettle();

    expect(selection?.service, ServiceOption.errands);
    expect(selection?.dropoff, isNull);
  });

  testWidgets('Eat Out returns the confirmed restaurant branch as the drop-off',
      (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final originalUser = AuthService.currentUser;
    AuthService.currentUser = User(name: 'Passenger');
    addTearDown(() => AuthService.currentUser = originalUser);
    final originalLauncher = UrlLauncherPlatform.instance;
    final launcher = _RecordingUrlLauncher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = originalLauncher);
    var selectedService = ServiceOption.express;
    ServicesSelection? selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selection = null;
                selection = await Navigator.of(context).push<ServicesSelection>(
                  MaterialPageRoute<ServicesSelection>(
                    builder: (_) =>
                        ServicesView(selectedService: selectedService),
                  ),
                );
                selectedService = selection?.service ?? selectedService;
              },
              child: const Text('Open services'),
            ),
          ),
        ),
      ),
    );

    for (final (restaurant, branch, latitude, longitude, facebookUrl, phone)
        in [
      (
        'Max & Bunny',
        'SM Branch',
        9.743318345512021,
        118.7390989745996,
        'https://www.facebook.com/maxandbunnyrestaurant',
        '+639177026649',
      ),
      (
        'Sabie Bakes',
        'BM Road Branch',
        9.765574270055104,
        118.76115291309709,
        'https://www.facebook.com/Sabie.Bakes.Cupcakes',
        '+639176231818',
      ),
    ]) {
      await tester.tap(find.text('Open services'));
      await tester.pumpAndSettle();
      final eatOut = tester.widget<WidgetButton>(
        find.widgetWithText(WidgetButton, 'Eat Out'),
      );
      final expectedColor = selectedService == ServiceOption.eatOut
          ? _destinationFill
          : Colors.white;
      expect(eatOut.mainColor, expectedColor);

      await tester.tap(find.text('Eat Out'));
      await tester.pumpAndSettle();

      expect(find.text('Where do you want to eat?'), findsOneWidget);
      expect(find.text('Max & Bunny'), findsOneWidget);
      expect(find.text('Sabie Bakes'), findsOneWidget);
      final logoImages = tester
          .widgetList<NetworkImageWidget>(find.byType(NetworkImageWidget))
          .map((image) => image.imageUrl);
      expect(logoImages, containsAll([AppImages.mnb, AppImages.sbb]));

      final restaurantCard = find.widgetWithText(WidgetButton, restaurant);
      final logo = find.descendant(
        of: restaurantCard,
        matching: find.byType(NetworkImageWidget),
      );
      final logoFill = find.ancestor(of: logo, matching: _imageFill());
      expect(tester.getRect(logoFill), tester.getRect(logo));
      expect(tester.getSize(logoFill), const Size.square(52));
      final clippedLogo = find.ancestor(
        of: logo,
        matching: find.byType(ClipRRect),
      );
      expect(tester.widget<ClipRRect>(clippedLogo).borderRadius,
          BorderRadius.circular(10));
      final arrow = find.descendant(
        of: restaurantCard,
        matching: find.byIcon(Icons.chevron_right_rounded),
      );
      expect(
          tester.getTopRight(restaurantCard).dx - tester.getTopRight(arrow).dx,
          lessThan(16));
      final region = find.descendant(
        of: restaurantCard,
        matching: find.byType(MouseRegion),
      );
      expect(
          tester.widget<MouseRegion>(region).cursor, SystemMouseCursors.click);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(restaurantCard));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: restaurantCard,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color ==
                    Colors.grey.shade200,
          ),
        ),
        findsOneWidget,
      );
      await mouse.removePointer();
      await tester.pump();
      await tester.tapAt(tester.getCenter(logo));
      await tester.pumpAndSettle();
      await tester.tap(find.text(branch));
      await tester.pumpAndSettle();
      expect(selection, isNull);
      expect(
        find.descendant(
          of: find.byType(ClipOval),
          matching: find.byType(NetworkImageWidget),
        ),
        findsOneWidget,
      );

      final roundFill =
          find.descendant(of: find.byType(ClipOval), matching: _imageFill());
      expect(tester.getSize(roundFill), const Size.square(66));
      await tester.tap(find.byTooltip('Close branch selection'));
      await tester.pumpAndSettle();
      expect(find.text('Where do you want to eat?'), findsOneWidget);
      expect(find.text('Set as Dropoff'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(selection, isNull);
      await tester.tap(restaurantCard);
      await tester.pumpAndSettle();
      await tester.tap(find.text(branch));
      await tester.pumpAndSettle();

      final orderInAdvance = find.text('Order in advance');
      expect(find.text('Dine in and help a driver earn!'), findsNothing);
      final branchDialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(branchDialog.contentPadding?.resolve(TextDirection.ltr).bottom, 8);
      final orderButton = tester.widget<WidgetButton>(
        find.widgetWithText(WidgetButton, 'Order in advance'),
      );
      expect(orderButton.mainColor, Colors.transparent);
      expect(orderButton.suppressInteraction, isTrue);

      Future<void> openOrderInAdvance() async {
        await tester.ensureVisible(orderInAdvance);
        await tester.pumpAndSettle();
        await tester.tap(orderInAdvance);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.text('Set as Dropoff'), findsNothing);
      }

      Offset closeButtonInset() {
        final dialogSurface = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            )
            .first;
        return tester.getTopRight(dialogSurface) -
            tester.getTopRight(find.byIcon(Icons.close));
      }

      final branchCloseInset = closeButtonInset();
      await openOrderInAdvance();
      expect(closeButtonInset(), branchCloseInset);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Set as Dropoff'), findsOneWidget);

      await openOrderInAdvance();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Set as Dropoff'), findsOneWidget);

      for (final (action, url) in [
        ('Message on Facebook', facebookUrl),
        ('Send a message', 'sms:$phone'),
        ('Contact', 'tel:$phone'),
      ]) {
        await openOrderInAdvance();
        final contactModal = find.ancestor(
          of: find.text('Contact'),
          matching: find.byType(Dialog),
        );
        final title = find.descendant(
          of: contactModal,
          matching: find.text(restaurant),
        );
        final subtitle = find.descendant(
          of: contactModal,
          matching: orderInAdvance,
        );
        expect(title, findsOneWidget);
        expect(subtitle, findsOneWidget);
        expect(
          tester.widget<Text>(title).style!.fontSize,
          greaterThan(tester.widget<Text>(subtitle).style!.fontSize!),
        );
        expect(tester.widget<Text>(title).style!.height, 1.15);
        expect(tester.widget<Text>(subtitle).style!.height, 1.15);
        expect(
          tester.getTopLeft(subtitle).dy,
          closeTo(tester.getBottomLeft(title).dy, 0.01),
        );
        expect(
            find.descendant(
                of: contactModal, matching: find.textContaining(' us')),
            findsNothing);
        final contactLogo = tester.widget<NetworkImageWidget>(find.descendant(
          of: contactModal,
          matching: find.byType(NetworkImageWidget),
        ));
        expect(contactLogo.imageUrl,
            restaurant == 'Max & Bunny' ? AppImages.mnb : AppImages.sbb);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(launcher.urls.last, url);
        expect(find.text('Set as Dropoff'), findsOneWidget);
        expect(selection, isNull);
      }

      await tester.tap(find.text('Set as Dropoff'));
      await tester.pumpAndSettle();

      expect(selection?.dropoff?.addressLine, '$restaurant $branch');
      expect(selection?.dropoff?.latLng.lat, latitude);
      expect(selection?.dropoff?.latLng.lng, longitude);
      expect(selection?.service, ServiceOption.eatOut);
      expect(
          selectedService.forDropoff(selection?.dropoff), ServiceOption.eatOut);
      expect(selectedService.label, 'Eat Out');
      expect(selectedService.subtitle, 'Ride & Dine');
      expect(find.text('Open services'), findsOneWidget);
    }
  });

  testWidgets('the three promo brands share one carousel', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: ServicesView(
          promotions: Future.value(_promotionsWithArtwork()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final carousel = find.byType(CarouselSlider);
    expect(carousel, findsOneWidget);
    expect(tester.widget<CarouselSlider>(carousel).itemCount, 3);
    expect(tester.getTopLeft(carousel).dx, 0);
    expect(tester.getSize(carousel), const Size(400, 360));
    expect(_promoImage('PPC TODA'), findsOneWidget);
    final firstImage = tester.getRect(_promoImage('PPC TODA'));
    final nextImage =
        tester.getRect(_promoImage('Max & Bunny', visible: false));
    expect(firstImage.size, const Size.square(360));
    expect(firstImage.left, closeTo(20, 0.01));
    expect(nextImage.left - firstImage.right, closeTo(20, 0.01));
    expect(find.text('PPC TODA'), findsNothing);
    expect(
      find.descendant(of: carousel, matching: find.byIcon(Icons.chevron_right)),
      findsNothing,
    );

    final indicator = find.byType(PageIndicatorWidget);
    final title = find.text('For You');
    expect(tester.getCenter(indicator).dy, tester.getCenter(title).dy);
    expect(tester.getTopRight(indicator).dx, closeTo(380, 0.01));
    expect(tester.widget<PageIndicatorWidget>(indicator).currentIndex, 0);
    expect(_promoDotColors(tester), [_blueDot, Colors.grey, Colors.grey]);
    expect(find.byTooltip('Previous promotion'), findsNothing);
    expect(find.byTooltip('Next promotion'), findsNothing);

    await _swipeToNextPromotion(tester);
    expect(tester.widget<PageIndicatorWidget>(indicator).currentIndex, 1);
    expect(_promoDotColors(tester), [Colors.grey, _blueDot, Colors.grey]);
    await tester.tap(_promoImage('Max & Bunny'));
    await tester.pumpAndSettle();
    expect(find.text('San Pedro Branch'), findsOneWidget);
    expect(find.text('BM Road Branch'), findsNothing);
    expect(find.text('Set as Dropoff'), findsOneWidget);

    final smBranch = find.widgetWithText(ActionButton, 'SM Branch');
    final unselected = tester.widget<ActionButton>(smBranch);
    expect(unselected.mainColor, Colors.white);
    expect(unselected.borderColor, Colors.grey.shade400);
    expect(unselected.style.color, Colors.grey.shade700);

    await tester.tap(smBranch);
    await tester.pumpAndSettle();
    final selected = tester.widget<ActionButton>(smBranch);
    expect(selected.borderColor, const Color(0xFF007BFF));
    expect(selected.style.color, const Color(0xFF007BFF));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _swipeToNextPromotion(tester);
    await tester.tap(_promoImage('Sabie Bakes'));
    await tester.pumpAndSettle();
    expect(find.text('BM Road Branch'), findsOneWidget);
    expect(find.text('San Pedro Branch'), findsNothing);
    expect(find.text('SM Branch'), findsNothing);
    expect(find.text('Set as Dropoff'), findsOneWidget);
  });

  testWidgets('wide promo pages fit complete square images below the grid', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: ServicesView(promotions: Future.value(_promotionsWithArtwork())),
      ),
    );
    await tester.pumpAndSettle();

    final carousel = find.byType(CarouselSlider);
    expect(tester.widget<CarouselSlider>(carousel).itemCount, 2);
    expect(_promoImage('PPC TODA'), findsOneWidget);
    expect(_promoImage('Max & Bunny'), findsOneWidget);
    expect(_promoImage('Sabie Bakes'), findsNothing);
    expect(_promoDotColors(tester), [_blueDot, _blueDot, Colors.grey]);
    await _swipeToNextPromotion(tester);
    expect(_promoImage('Sabie Bakes'), findsOneWidget);
    expect(_promoDotColors(tester), [Colors.grey, Colors.grey, _blueDot]);

    for (final screen in [const Size(1440, 900), const Size(1200, 600)]) {
      await tester.binding.setSurfaceSize(screen);
      await tester.pumpAndSettle();

      expect(tester.widget<CarouselSlider>(carousel).itemCount, 1);
      expect(_promoDotColors(tester), [_blueDot, _blueDot, _blueDot]);
      final images = ['PPC TODA', 'Max & Bunny', 'Sabie Bakes']
          .map((brand) => tester.getRect(_promoImage(brand)))
          .toList();
      expect(images.first.left, closeTo(20, 0.01));
      for (var index = 0; index < images.length; index++) {
        final image = images[index];
        expect(image.height, closeTo(image.width, 0.01));
        expect(image.bottom, lessThanOrEqualTo(screen.height - 19.99));
        if (index > 0) {
          expect(image.left - images[index - 1].right, closeTo(20, 0.01));
        }
      }
    }
  });

  testWidgets('Services recovers after a temporary collapsed viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: ServicesView(promotions: Future.value(_promotionsWithArtwork())),
      ),
    );
    await tester.pumpAndSettle();

    for (final screen in [
      const Size(1, 1),
      const Size(1, 640),
      const Size(400, 1),
      const Size(70, 100),
      const Size(400, 800),
    ]) {
      await tester.binding.setSurfaceSize(screen);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Viewport $screen');
    }

    expect(find.text('Services'), findsOneWidget);
    expect(find.text('For You'), findsOneWidget);
    expect(_promoDotColors(tester), [_blueDot, Colors.grey, Colors.grey]);
  });

  testWidgets('partner branches are selectable without promotional artwork', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final originalUser = AuthService.currentUser;
    AuthService.currentUser = User(name: 'Passenger');
    addTearDown(() => AuthService.currentUser = originalUser);
    ServicesSelection? selection;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selection = await Navigator.of(context).push<ServicesSelection>(
                  MaterialPageRoute<ServicesSelection>(
                    builder: (_) => ServicesView(
                      promotions: Future.value(<promo.Banner>[]),
                    ),
                  ),
                );
              },
              child: const Text('Open services'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open services'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a partner drop-off'), findsNothing);
    expect(_promoImage('Max & Bunny'), findsOneWidget);
    expect(tester.getSize(_promoImage('Max & Bunny')), const Size.square(360));
    expect(tester.getSize(find.byType(CarouselSlider)), const Size(400, 360));

    await _swipeToNextPromotion(tester);
    await tester.tap(_promoImage('Sabie Bakes'));
    await tester.pumpAndSettle();
    expect(find.text('BM Road Branch'), findsOneWidget);
    expect(find.text('SM Branch'), findsNothing);
    expect(selection, isNull);
    await tester.tap(find.text('Set as Dropoff'));
    await tester.pumpAndSettle();

    expect(selection?.service, isNull);
    expect(selection?.dropoff?.addressLine, 'Sabie Bakes BM Road Branch');
    expect(selection?.dropoff?.latLng.lat, 9.765574270055104);
    expect(selection?.dropoff?.latLng.lng, 118.76115291309709);
  });
}
