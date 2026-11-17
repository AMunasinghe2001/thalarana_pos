import 'package:flutter_bloc/flutter_bloc.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';

class AccountsState {
  const AccountsState(
    this.range, {
    this.loading = true,
    this.report,
    this.error,
  });
  final ReportRange range;
  final bool loading;
  final BusinessReport? report;
  final String? error;
}

class AccountsCubit extends Cubit<AccountsState> {
  AccountsCubit(this.repository)
    : super(
        AccountsState(
          ReportRange.forPeriod(ReportPeriod.day, BusinessDate.today()),
        ),
      );
  final AccountsRepository repository;
  int _request = 0;
  Future<void> load([ReportRange? range]) async {
    final requestedRange = range ?? state.range;
    final request = ++_request;
    emit(AccountsState(requestedRange));
    try {
      final report = await repository.fetch(requestedRange);
      if (!isClosed && request == _request) {
        emit(AccountsState(requestedRange, loading: false, report: report));
      }
    } catch (e) {
      if (!isClosed && request == _request) {
        emit(
          AccountsState(
            requestedRange,
            loading: false,
            error: accountsError(e),
          ),
        );
      }
    }
  }
}
