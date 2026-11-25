import 'package:flutter_bloc/flutter_bloc.dart';
import '../../accounts/data/business_report.dart';
import '../data/order_history_repository.dart';

class OrderHistoryState {
  const OrderHistoryState(
    this.filter, {
    this.orders = const [],
    this.loading = true,
    this.loadingMore = false,
    this.hasMore = false,
    this.error,
  });
  final HistoryFilter filter;
  final List<PastOrder> orders;
  final bool loading, loadingMore, hasMore;
  final String? error;
}

class OrderHistoryCubit extends Cubit<OrderHistoryState> {
  OrderHistoryCubit(this.repository)
    : super(
        OrderHistoryState(
          HistoryFilter(
            range: ReportRange.forPeriod(
              ReportPeriod.day,
              BusinessDate.today(),
            ),
          ),
        ),
      );
  final OrderHistoryRepository repository;
  int _generation = 0;
  bool _refreshing = false;
  Future<void> load([
    HistoryFilter? filter,
    bool preserveExisting = false,
  ]) async {
    if (preserveExisting && _refreshing) return;
    final selected = filter ?? state.filter;
    final previous = state;
    final generation = ++_generation;
    _refreshing = true;
    emit(
      OrderHistoryState(
        selected,
        loading: !preserveExisting,
        orders: preserveExisting ? previous.orders : const [],
        hasMore: preserveExisting && previous.hasMore,
      ),
    );
    try {
      final page = await repository.fetch(selected);
      if (!isClosed && generation == _generation) {
        emit(
          OrderHistoryState(
            selected,
            loading: false,
            orders: page.orders,
            hasMore: page.hasMore,
          ),
        );
      }
    } catch (e) {
      if (!isClosed && generation == _generation) {
        emit(
          OrderHistoryState(
            selected,
            loading: false,
            orders: preserveExisting ? previous.orders : const [],
            hasMore: preserveExisting && previous.hasMore,
            error: historyError(e),
          ),
        );
      }
    } finally {
      if (generation == _generation) _refreshing = false;
    }
  }

  Future<void> more() async {
    if (state.loading ||
        state.loadingMore ||
        !state.hasMore ||
        state.orders.isEmpty) {
      return;
    }
    final previous = state;
    final generation = _generation;
    emit(
      OrderHistoryState(
        previous.filter,
        loading: false,
        loadingMore: true,
        orders: previous.orders,
        hasMore: true,
      ),
    );
    try {
      final page = await repository.fetch(
        previous.filter,
        before: previous.orders.lastWhere((order) => !order.isUnpaid),
      );
      if (!isClosed && generation == _generation) {
        emit(
          OrderHistoryState(
            previous.filter,
            loading: false,
            orders: List.unmodifiable(
              ([
                ...previous.orders,
                ...page.orders.where(
                  (next) => !previous.orders.any((old) => old.id == next.id),
                ),
              ]..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
            ),
            hasMore: page.hasMore,
          ),
        );
      }
    } catch (e) {
      if (!isClosed && generation == _generation) {
        emit(
          OrderHistoryState(
            previous.filter,
            loading: false,
            orders: previous.orders,
            hasMore: true,
            error: historyError(e),
          ),
        );
      }
    }
  }
}
