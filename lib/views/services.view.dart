import 'dart:math' as math;

import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pwa/constants/images.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/models/banner.dart' as promo;
import 'package:pwa/models/coordinates.model.dart';
import 'package:pwa/requests/travail.request.dart';
import 'package:pwa/services/alert.service.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/utils/functions.dart' show buildFacebookSupportDialog;
import 'package:pwa/views/login.view.dart';
import 'package:pwa/widgets/button.widget.dart';
import 'package:pwa/widgets/network_image.widget.dart';
import 'package:pwa/widgets/page_indicator.widget.dart';
import 'package:pwa/widgets/web_view.widget.dart';
import 'package:url_launcher/url_launcher.dart';

const _navy = Color(0xFF030744);
const _blue = Color(0xFF007BFF);
const _pagePadding = 20.0;
const _servicesHeaderHeight = 83.0;
const _servicesHeaderButtonSize = 58.0;
const _servicesHeaderEdgePadding = 4.0;
const _servicesTitleSpacing = 2.0;
const _promotionHeadingGap = 12.0;
const _promosSectionTitle = 'For You';
const _orderInAdvanceLabel = 'Order in advance';
const _pageContentPadding = EdgeInsets.symmetric(
  horizontal: _pagePadding,
);

typedef ServicesSelection = ({ServiceOption? service, Address? dropoff});

class ServicesView extends StatelessWidget {
  const ServicesView({
    super.key,
    this.promotions,
    this.selectedService = ServiceOption.express,
  });

  final Future<List<promo.Banner>>? promotions;
  final ServiceOption selectedService;

  @override
  Widget build(BuildContext context) {
    final promotions = this.promotions;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= _pagePadding * 2 ||
            constraints.maxHeight <= _servicesHeaderHeight) {
          return const SizedBox.shrink();
        }

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: const PreferredSize(
            preferredSize: Size.fromHeight(_servicesHeaderHeight),
            child: SafeArea(
              bottom: false,
              child: _ServicesHeader(),
            ),
          ),
          body: SafeArea(
            top: false,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    _pagePadding,
                    _pagePadding,
                    _pagePadding,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _ServiceGrid(
                      viewportAspectRatio: constraints.biggest.aspectRatio,
                      selectedService: selectedService,
                    ),
                  ),
                ),
                if (promotions != null) ...[
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
                  _PromotionsSection(
                    promotions: promotions,
                    viewportAspectRatio: constraints.biggest.aspectRatio,
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: _pagePadding)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ServicesHeader extends StatelessWidget {
  const _ServicesHeader();

  Widget _headerButton({
    required String tooltip,
    required IconData icon,
    required EdgeInsets iconPadding,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: WidgetButton(
        onTap: onTap,
        child: SizedBox.square(
          dimension: _servicesHeaderButtonSize,
          child: Center(
            child: Padding(
              padding: iconPadding,
              child: Icon(icon, color: _navy, size: 38),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const leadingWidth = _servicesHeaderEdgePadding +
            _servicesHeaderButtonSize +
            _servicesTitleSpacing;
        if (constraints.maxWidth < leadingWidth ||
            constraints.maxHeight < _servicesHeaderHeight) {
          return const SizedBox.shrink();
        }
        final canShowHelp = constraints.maxWidth >= leadingWidth * 2;

        return Column(
          children: [
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(width: _servicesHeaderEdgePadding),
                _headerButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: Icons.chevron_left,
                  iconPadding:
                      const EdgeInsets.only(top: 2, right: 4, bottom: 2),
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: _servicesTitleSpacing),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text(
                      'Services',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        height: 1,
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                        color: _navy,
                      ),
                    ),
                  ),
                ),
                if (canShowHelp) ...[
                  const SizedBox(width: _servicesTitleSpacing),
                  _headerButton(
                    tooltip: 'Services help',
                    icon: Icons.help_outline_rounded,
                    iconPadding:
                        const EdgeInsets.only(top: 2, left: 4, bottom: 2),
                    onTap: () => AlertService().showAppAlert(
                      isCustom: true,
                      customWidget: const _ServicesHelpContent(),
                    ),
                  ),
                  const SizedBox(width: _servicesHeaderEdgePadding),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Divider(
              height: 1,
              thickness: 1,
              color: _navy.withValues(alpha: 0.15),
            ),
          ],
        );
      },
    );
  }
}

class _ServicesHelpContent extends StatelessWidget {
  const _ServicesHelpContent();

  @override
  Widget build(BuildContext context) {
    const services = [
      (
        ServiceOption.express,
        'Book an entire tricycle for up to 4 passengers and enjoy a direct '
            'ride to your destination.',
      ),
      (
        ServiceOption.errands,
        'Send parcels, pick up items, and get your everyday errands done '
            'conveniently.',
      ),
      (
        ServiceOption.explore,
        'Discover and book accommodations, tour packages, and local experiences.',
      ),
      (
        ServiceOption.eatOut,
        'Discover our partner eateries, book a ride, and contact them for '
            'advance orders.',
      ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: _navy, fontSize: 14, height: 1.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'About Our Services',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  for (final (service, description) in services) ...[
                    const SizedBox(height: 16),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${service.label}: ',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(
                            text: service.subtitle,
                            style: const TextStyle(fontWeight: FontWeight.w400),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(description),
                  ],
                  const SizedBox(height: 20),
                  ActionButton(
                    height: 38,
                    borderRadius: 1000,
                    text: 'Got it',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum ServiceOption {
  express(Icons.electric_rickshaw_outlined, 'Express', 'Exclusive Ride'),
  errands(Icons.inventory_2_outlined, 'Errands', 'Pick & Drop'),
  explore(Icons.explore_outlined, 'Explore', 'Stay & Tour'),
  eatOut(Icons.restaurant_outlined, 'EatOut', 'Ride & Dine');

  const ServiceOption(this.icon, this.label, this.subtitle);

  final IconData icon;
  final String label;
  final String subtitle;

  bool get canBook => this == express || this == eatOut;
}

class _ServiceGrid extends StatefulWidget {
  const _ServiceGrid({
    required this.viewportAspectRatio,
    required this.selectedService,
  });

  final double viewportAspectRatio;
  final ServiceOption selectedService;

  @override
  State<_ServiceGrid> createState() => _ServiceGridState();
}

class _ServiceGridState extends State<_ServiceGrid> {
  bool _openingExplore = false;

  Future<void> _openExplore() async {
    if (_openingExplore) return;
    setState(() => _openingExplore = true);
    try {
      if (!AuthService.isLoggedIn()) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const LoginView(returnToCaller: true),
          ),
        );
      }
      if (!mounted || !AuthService.isLoggedIn()) return;

      final url = await TravailRequest().createLaunchUrl();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => WebViewWidget(
            title: 'Explore',
            selectedUrl: url,
            trailing: Tooltip(
              message: 'Open in browser',
              child: WidgetButton(
                mouseCursor: SystemMouseCursors.click,
                borderRadius: 24,
                onTap: () async {
                  try {
                    if (await launchUrl(
                      url,
                      mode: LaunchMode.externalApplication,
                      webOnlyWindowName: '_blank',
                    )) {
                      return;
                    }
                  } catch (_) {
                    // Keep the webview available if the browser cannot open.
                  }
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Could not open the browser.')),
                    );
                  }
                },
                child: const SizedBox.square(
                  dimension: 48,
                  child: Icon(Icons.open_in_new, color: _navy),
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error is TravailProfileRequired
              ? 'Add your full name and a Philippine mobile number to your profile to use Explore.'
              : 'Could not open Explore. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingExplore = false);
    }
  }

  VoidCallback? _tapAction(BuildContext context, ServiceOption service) {
    return switch (service) {
      ServiceOption.express => () => Navigator.of(context)
          .pop<ServicesSelection>((service: service, dropoff: null)),
      ServiceOption.eatOut => () => _openPartnerDropoff(
            context,
            service: service,
          ),
      ServiceOption.explore =>
        TravailRequest.isConfigured && !_openingExplore ? _openExplore : null,
      ServiceOption.errands => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    // Give standard portrait viewports four columns between ratios 0.4 and 0.6.
    final columns = (2 + widget.viewportAspectRatio * 5)
        .clamp(3, ServiceOption.values.length)
        .floor();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final spacing = math.min(8.0, width / 12);
        final tileSize = (width - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final service in ServiceOption.values)
              SizedBox.square(
                dimension: tileSize,
                child: _ServiceTile(
                  service: service,
                  selected:
                      service == widget.selectedService && service.canBook,
                  isLoading:
                      service == ServiceOption.explore && _openingExplore,
                  onTap: _tapAction(context, service),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.service,
    required this.selected,
    required this.isLoading,
    this.onTap,
  });

  final ServiceOption service;
  final bool selected;
  final bool isLoading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    final foregroundColor = selected ? _blue : _navy;
    final tile = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? _blue : _navy.withValues(alpha: 0.15),
        ),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _blue,
                  semanticsLabel: 'Opening Explore',
                ),
              )
            else
              Icon(service.icon, color: foregroundColor, size: 22),
            const SizedBox(height: 4),
            Text(
              service.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 12,
                height: 1.15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              service.subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 10,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: onTap == null
          ? tile
          : WidgetButton(
              borderRadius: 8,
              mainColor:
                  selected ? _blue.withValues(alpha: 0.08) : Colors.white,
              useDefaultHoverColor: false,
              onTap: onTap,
              child: tile,
            ),
    );
  }
}

class _PromotionsSection extends StatelessWidget {
  const _PromotionsSection({
    required this.promotions,
    required this.viewportAspectRatio,
  });

  final Future<List<promo.Banner>> promotions;
  final double viewportAspectRatio;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<promo.Banner>>(
      future: promotions,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: _pageContentPadding,
                  child: _SectionTitle(_promosSectionTitle),
                ),
                SizedBox(height: _promotionHeadingGap),
                Center(child: CircularProgressIndicator(color: _blue)),
              ],
            ),
          );
        }
        final slides = [
          for (final banner in snapshot.data ?? const <promo.Banner>[])
            if (sanitizeImageUrl(banner.photo).isNotEmpty)
              _Promotion.fromBanner(banner),
        ];
        final partnersWithArtwork =
            slides.map((slide) => slide.partner).toSet();
        slides.addAll([
          for (final partner in _PromotionPartner.values)
            if (!partnersWithArtwork.contains(partner))
              _Promotion(photo: partner.logo, partner: partner),
        ]);
        return SliverLayoutBuilder(
          builder: (context, constraints) {
            final viewportWidth = constraints.crossAxisExtent;
            final contentWidth = viewportWidth - _pagePadding * 2;
            if (contentWidth <= 0 || constraints.viewportMainAxisExtent <= 0) {
              return const SliverToBoxAdapter();
            }

            final headingHeight = MediaQuery.textScalerOf(context).scale(24);
            final viewportHeight = constraints.viewportMainAxisExtent;
            final scrollableImageHeight = math.max(
              viewportHeight / 2,
              viewportHeight -
                  headingHeight -
                  _promotionHeadingGap -
                  _pagePadding,
            );
            final firstScreenImageHeight =
                scrollableImageHeight - constraints.precedingScrollExtent;
            final wide = viewportAspectRatio >= 0.6;
            // Short windows can scroll the grid away to reveal the full slide.
            final heightLimit =
                wide && firstScreenImageHeight >= scrollableImageHeight / 4
                    ? firstScreenImageHeight
                    : scrollableImageHeight;
            final imagesPerPage = wide
                ? math.min(
                    slides.length,
                    ((contentWidth + _pagePadding) /
                            (heightLimit + _pagePadding))
                        .ceil(),
                  )
                : 1;
            final imageSize = math.min(
              heightLimit,
              (contentWidth - _pagePadding * (imagesPerPage - 1)) /
                  imagesPerPage,
            );

            if (imageSize <= 0) {
              return const SliverToBoxAdapter();
            }

            return SliverToBoxAdapter(
              child: _PromotionsCarousel(
                key: ValueKey(imagesPerPage),
                slides: slides,
                imagesPerPage: imagesPerPage,
                imageSize: imageSize,
                headingHeight: headingHeight,
                viewportFraction:
                    (viewportWidth - _pagePadding) / viewportWidth,
              ),
            );
          },
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: _navy,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

enum _PromotionPartner {
  maxAndBunny(
    label: 'Max & Bunny',
    host: 'mnb.com',
    logo: AppImages.mnb,
    facebookUrl: 'https://www.facebook.com/maxandbunnyrestaurant',
    phoneNumber: '+639177026649',
    branches: [
      ('San Pedro Branch', 9.762115888944837, 118.75241723828879),
      ('SM Branch', 9.743318345512021, 118.7390989745996),
    ],
  ),
  sabieBakes(
    label: 'Sabie Bakes',
    host: 'sbb.com',
    logo: AppImages.sbb,
    facebookUrl: 'https://www.facebook.com/Sabie.Bakes.Cupcakes',
    phoneNumber: '+639176231818',
    branches: [
      ('BM Road Branch', 9.765574270055104, 118.76115291309709),
    ],
  );

  const _PromotionPartner({
    required this.label,
    required this.host,
    required this.logo,
    required this.facebookUrl,
    required this.phoneNumber,
    required this.branches,
  });

  final String label;
  final String host;
  final String logo;
  final String facebookUrl;
  final String phoneNumber;
  final List<(String, double, double)> branches;

  static _PromotionPartner? forHost(String host) {
    for (final partner in values) {
      if (host == partner.host || host.endsWith('.${partner.host}')) {
        return partner;
      }
    }
    return null;
  }
}

class _Promotion {
  const _Promotion({required this.photo, this.link, this.partner});

  factory _Promotion.fromBanner(promo.Banner banner) {
    final link = _parseLink(banner.link ?? '');
    return _Promotion(
      photo: sanitizeImageUrl(banner.photo),
      link: link,
      partner: _PromotionPartner.forHost(link?.host.toLowerCase() ?? ''),
    );
  }

  final String photo;
  final Uri? link;
  final _PromotionPartner? partner;

  static Uri? _parseLink(String rawLink) {
    final link = rawLink.trim();
    if (link.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(link.contains('://') ? link : 'https://$link');
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    return uri;
  }
}

class _PromotionsCarousel extends StatefulWidget {
  const _PromotionsCarousel({
    super.key,
    required this.slides,
    required this.imagesPerPage,
    required this.imageSize,
    required this.headingHeight,
    required this.viewportFraction,
  });

  final List<_Promotion> slides;
  final int imagesPerPage;
  final double imageSize;
  final double headingHeight;
  final double viewportFraction;

  @override
  State<_PromotionsCarousel> createState() => _PromotionsCarouselState();
}

class _PromotionsCarouselState extends State<_PromotionsCarousel> {
  final _index = ValueNotifier(0);

  @override
  void dispose() {
    _index.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = (widget.slides.length / widget.imagesPerPage).ceil();
    final multiple = pageCount > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _pageContentPadding,
          child: SizedBox(
            height: widget.headingHeight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Flexible(
                  flex: 2,
                  child: _SectionTitle(_promosSectionTitle),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _index,
                    builder: (_, page, __) {
                      final count = widget.slides.length;
                      final first = page * widget.imagesPerPage;
                      final end = math.min(first + widget.imagesPerPage, count);
                      final visible = first + 1 == end
                          ? '${first + 1}'
                          : '${first + 1} to $end';
                      return Semantics(
                        label: '$_promosSectionTitle, items $visible of $count',
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: PageIndicatorWidget(
                            count: count,
                            currentIndex: first,
                            activeCount: end - first,
                            activeSize: 6,
                            activeColor: _blue,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: _promotionHeadingGap),
        CarouselSlider.builder(
          itemCount: pageCount,
          options: CarouselOptions(
            height: widget.imageSize,
            viewportFraction: widget.viewportFraction,
            enableInfiniteScroll: multiple,
            scrollPhysics:
                multiple ? null : const NeverScrollableScrollPhysics(),
            onPageChanged: (index, _) => _index.value = index,
          ),
          itemBuilder: (context, page, _) {
            final start = page * widget.imagesPerPage;
            final end =
                math.min(start + widget.imagesPerPage, widget.slides.length);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: _pagePadding / 2),
              child: Row(
                children: [
                  for (var index = start; index < end; index++) ...[
                    if (index > start) const SizedBox(width: _pagePadding),
                    SizedBox.square(
                      dimension: widget.imageSize,
                      child: _PromotionCard(widget.slides[index]),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

Future<void> _openPartnerDropoff(
  BuildContext context, {
  _PromotionPartner? partner,
  ServiceOption? service,
}) async {
  final dropoff = await showDialog<Address>(
    context: context,
    builder: (_) => _PartnerDropoffDialog(partner: partner),
  );
  if (dropoff != null && context.mounted) {
    Navigator.of(context)
        .pop<ServicesSelection>((service: service, dropoff: dropoff));
  }
}

class _PromotionCard extends StatelessWidget {
  const _PromotionCard(this.promotion);

  final _Promotion promotion;

  Future<void> _openLink(BuildContext context, Uri uri) async {
    if (!kIsWeb &&
        (uri.host == 'facebook.com' || uri.host == 'www.facebook.com')) {
      final facebookAppUri = Uri.parse(
        'fb://facewebmodal/f?href=${Uri.encodeComponent(uri.toString())}',
      );
      try {
        if (await canLaunchUrl(facebookAppUri) &&
            await launchUrl(facebookAppUri,
                mode: LaunchMode.externalApplication)) {
          return;
        }
      } catch (_) {
        // Fall back to the web link.
      }
    }

    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // Show the same feedback when the platform cannot launch the link.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this promotion.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = promotion.link;
    final partner = promotion.partner;
    final VoidCallback? onTap;
    if (partner != null) {
      onTap = () => _openPartnerDropoff(context, partner: partner);
    } else {
      onTap = link == null ? null : () => _openLink(context, link);
    }
    final artwork = IgnorePointer(
      child: SizedBox.expand(
        child: NetworkImageWidget(
          imageUrl: promotion.photo,
          fit: BoxFit.contain,
          errorWidget: (_, __, ___) => partner == null
              ? const Text('Promotion image unavailable')
              : const Icon(Icons.storefront_outlined, color: _navy),
        ),
      ),
    );

    return Semantics(
      label: partner?.label ?? 'PPC TODA',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: onTap == null
            ? artwork
            : WidgetButton(
                onTap: onTap,
                borderRadius: 8,
                mainColor: Colors.transparent,
                suppressInteraction: true,
                child: artwork,
              ),
      ),
    );
  }
}

class _PartnerLogo extends StatelessWidget {
  const _PartnerLogo({
    required this.partner,
    required this.size,
    this.circular = false,
  });

  final _PromotionPartner partner;
  final double size;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final logo = SizedBox.square(
      dimension: size,
      child: NetworkImageWidget(
        imageUrl: partner.logo,
        fit: BoxFit.contain,
        errorWidget: (_, __, ___) =>
            const Icon(Icons.storefront_outlined, color: _navy),
      ),
    );
    return circular
        ? ClipOval(child: logo)
        : ClipRRect(borderRadius: BorderRadius.circular(10), child: logo);
  }
}

class _PartnerDropoffDialog extends StatefulWidget {
  const _PartnerDropoffDialog({this.partner});

  final _PromotionPartner? partner;

  @override
  State<_PartnerDropoffDialog> createState() => _PartnerDropoffDialogState();
}

class _PartnerDropoffDialogState extends State<_PartnerDropoffDialog> {
  late _PromotionPartner? _partner = widget.partner;
  int _selected = 0;
  bool _showOrderInAdvance = false;

  void _confirmDropoff(_PromotionPartner partner) {
    if (!AuthService.isLoggedIn()) {
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const LoginView()),
      );
      return;
    }
    final (name, latitude, longitude) = partner.branches[_selected];
    Navigator.of(context).pop(
      Address(
        addressLine: '${partner.label} $name',
        coordinates: Coordinates(latitude, longitude),
      ),
    );
  }

  Widget _buildPartnerChoices() {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      scrollable: true,
      title: const Text(
        'Where do you want to eat?',
        textAlign: TextAlign.center,
        style:
            TextStyle(color: _navy, fontSize: 20, fontWeight: FontWeight.w600),
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            for (final partner in _PromotionPartner.values)
              WidgetButton(
                borderRadius: 12,
                mouseCursor: SystemMouseCursors.click,
                onTap: () => setState(() => _partner = partner),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _navy.withValues(alpha: 0.14)),
                  ),
                  child: Row(
                    children: [
                      IgnorePointer(
                        child: _PartnerLogo(partner: partner, size: 52),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          partner.label,
                          style: const TextStyle(
                            color: _navy,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFF757575),
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final partner = _partner;
    if (partner == null) {
      return _buildPartnerChoices();
    }
    if (_showOrderInAdvance) {
      void showBranchPicker() => setState(() => _showOrderInAdvance = false);

      return PopScope<Address>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            showBranchPicker();
          }
        },
        child: buildFacebookSupportDialog(
          title: partner.label,
          subtitle: _orderInAdvanceLabel,
          leading: _PartnerLogo(partner: partner, size: 48),
          facebookUrl: partner.facebookUrl,
          smsUrl: 'sms:${partner.phoneNumber}',
          telUrl: 'tel:${partner.phoneNumber}',
          useRestaurantLabels: true,
          onClose: showBranchPicker,
        ),
      );
    }
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      scrollable: true,
      contentPadding: EdgeInsets.fromLTRB(
        24,
        Theme.of(context).useMaterial3 ? 16 : 20,
        24,
        8,
      ),
      titlePadding: EdgeInsets.zero,
      title: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(50, 24, 50, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child:
                      _PartnerLogo(partner: partner, size: 66, circular: true),
                ),
                const SizedBox(height: 6),
                Text(
                  partner.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          PositionedDirectional(
            // Include the contact dialog's 1 px border in the inset.
            top: 9,
            end: 7,
            child: Tooltip(
              message: 'Close branch selection',
              child: SizedBox.square(
                dimension: 44,
                child: WidgetButton(
                  onTap: () => setState(() {
                    _partner = null;
                    _selected = 0;
                  }),
                  mainColor: Colors.transparent,
                  useDefaultHoverColor: false,
                  interactionColor: const Color(0x14030744),
                  borderRadius: 1000,
                  mouseCursor: SystemMouseCursors.click,
                  child: const Center(
                    child: Icon(Icons.close, size: 28, color: _navy),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, branch) in partner.branches.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Semantics(
                  selected: index == _selected,
                  child: ActionButton(
                    text: branch.$1,
                    mainColor: Colors.white,
                    borderColor:
                        index == _selected ? _blue : Colors.grey.shade400,
                    style: TextStyle(
                      color: index == _selected ? _blue : Colors.grey.shade700,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    onTap: () => setState(() => _selected = index),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            ActionButton(
              text: 'Set as Dropoff',
              onTap: () => _confirmDropoff(partner),
            ),
            const SizedBox(height: 4),
            WidgetButton(
              borderRadius: 8,
              mouseCursor: SystemMouseCursors.click,
              mainColor: Colors.transparent,
              suppressInteraction: true,
              onTap: () => setState(() => _showOrderInAdvance = true),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                child: Text(
                  _orderInAdvanceLabel,
                  style: TextStyle(
                    color: _blue,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
