import 'package:get/get.dart';
import 'package:stacked/stacked.dart';
import 'package:flutter/material.dart';
import 'package:pwa/view_models/home.vm.dart';
import 'package:pwa/widgets/button.widget.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/view_models/history.vm.dart';
import 'package:pwa/widgets/list_view.widget.dart';
import 'package:pwa/widgets/order_list_item.widget.dart';

class HistoryView extends StatefulWidget {
  const HistoryView(
    this.hvm, {
    this.onUseHistoryRoute,
    this.createViewModel = HistoryViewModel.new,
    super.key,
  });

  final HomeViewModel hvm;
  final HistoryViewModel Function() createViewModel;
  final VoidCallback? onUseHistoryRoute;

  @override
  State<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<HistoryView> {
  late final HistoryViewModel vm = widget.createViewModel();
  final ScrollController _scrollController = ScrollController();
  bool _isLoadingMore = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.position.extentAfter <= 80 &&
          !_isLoadingMore &&
          !vm.isBusy) {
        _loadMore();
      }
    });
  }

  _loadMore() async {
    setState(() => _isLoadingMore = true);
    await vm.getOrders(initialLoading: false);
    if (mounted) setState(() => _isLoadingMore = false);
  }

  _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    await vm.getOrders();
    if (mounted) setState(() => _isRefreshing = false);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<HistoryViewModel>.reactive(
      viewModelBuilder: () => vm,
      onViewModelReady: (vm) => vm.initialise(),
      builder: (context, vm, child) {
        final mediaQuery = MediaQuery.of(context);
        return Scaffold(
          backgroundColor: Colors.white,
          body: Padding(
            padding: EdgeInsets.only(
              top: mediaQuery.padding.top,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // The web viewport can briefly collapse during a resize or restart.
                const headerHeight = 12 + 58 + 12 + 1;
                if (constraints.maxWidth < 160 ||
                    constraints.maxHeight < headerHeight + 4) {
                  return const SizedBox.shrink();
                }
                return _buildHistory();
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildHistory() {
    return Column(
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            const SizedBox(width: 4),
            WidgetButton(
              onTap: () {
                Get.back();
              },
              child: const SizedBox(
                width: 58,
                height: 58,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 2,
                      right: 4,
                      bottom: 2,
                    ),
                    child: Icon(
                      Icons.chevron_left,
                      color: Color(0xFF030744),
                      size: 38,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Flexible(
              child: Text(
                "History",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  height: 1,
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF030744),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Divider(
          height: 1,
          thickness: 1,
          color: const Color(0xFF030744).withValues(alpha: 0.15),
        ),
        Expanded(
          child: vm.isBusy
              ? Column(
                  children: [
                    LinearProgressIndicator(
                      color: const Color(
                        0xFF007BFF,
                      ),
                      backgroundColor: const Color(
                        0xFF007BFF,
                      ).withValues(alpha: 0.25),
                    ),
                  ],
                )
              : vm.hasError
                  ? Center(
                      child: SingleChildScrollView(child: _buildErrorWidget()))
                  : vm.orders.isEmpty
                      ? Center(
                          child:
                              SingleChildScrollView(child: _buildEmptyWidget()))
                      : ListViewWidget(
                          items: vm.orders,
                          controller: _scrollController,
                          isLoadingMore: _isLoadingMore,
                          onRefresh: _refresh,
                          currentPage: vm.queryPage,
                          padding: const EdgeInsets.fromLTRB(
                            20,
                            12,
                            20,
                            12,
                          ),
                          removeFirstItemTopPadding: true,
                          removeLastItemBottomPadding: true,
                          itemBuilder: (context, order, index) {
                            return OrderListItem(
                              order: order,
                              hvm: widget.hvm,
                              onUseHistoryRoute: widget.onUseHistoryRoute,
                              onTap: () {
                                if (!AuthService.inReviewMode()) {
                                  vm.openOrderDetails(
                                    order: order,
                                    hvm: widget.hvm,
                                    onUseHistoryRoute: widget.onUseHistoryRoute,
                                  );
                                }
                              },
                            );
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildErrorWidget() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.warning_amber_outlined,
          color: const Color(0xFF030744).withValues(alpha: 0.5),
          size: 75,
        ),
        const SizedBox(height: 12),
        Text(
          "An error occurred",
          style: TextStyle(
            height: 1,
            fontSize: 20,
            color: const Color(0xFF030744).withValues(alpha: 0.5),
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          "Please try again later",
          style: TextStyle(
            height: 1,
            color: const Color(0xFF030744).withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyWidget() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.cancel_presentation,
          color: const Color(0xFF030744).withValues(alpha: 0.5),
          size: 75,
        ),
        const SizedBox(height: 12),
        Text(
          "No bookings yet",
          style: TextStyle(
            height: 1,
            fontSize: 20,
            color: const Color(0xFF030744).withValues(alpha: 0.5),
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          "Your bookings will appear here",
          style: TextStyle(
            height: 1,
            color: const Color(0xFF030744).withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}
