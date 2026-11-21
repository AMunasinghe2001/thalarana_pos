import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';
import '../data/daily_summary_repository.dart';

class DailySummaryState {
  const DailySummaryState(
    this.date, {
    this.loading = true,
    this.summary,
    this.error,
  });
  final DateTime date;
  final bool loading;
  final DailySalesSummary? summary;
  final String? error;
}

class DailySummaryCubit extends Cubit<DailySummaryState> {
  DailySummaryCubit(this.repository)
    : super(DailySummaryState(BusinessDate.today()));
  final DailySummaryRepository repository;
  int _request = 0;
  Future<void> load([DateTime? date, bool preserveCurrent = false]) async {
    final selected = BusinessDate.date(date ?? state.date);
    final previous = state;
    final request = ++_request;
    emit(
      DailySummaryState(
        selected,
        loading: true,
        summary: preserveCurrent ? previous.summary : null,
      ),
    );
    try {
      final summary = await repository.fetch(selected);
      if (!isClosed && request == _request) {
        emit(DailySummaryState(selected, loading: false, summary: summary));
      }
    } catch (error) {
      final message = error is PostgrestException && error.code == 'PGRST202'
          ? 'Daily summary is not installed yet. Run supabase/daily_sales_summary.sql in SQL Editor.'
          : accountsError(error);
      if (!isClosed && request == _request) {
        emit(
          DailySummaryState(
            selected,
            loading: false,
            summary: preserveCurrent ? previous.summary : null,
            error: message,
          ),
        );
      }
    }
  }
}
