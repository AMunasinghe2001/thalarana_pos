import 'package:flutter/material.dart';
import '../../admin/presentation/admin_home_page.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';

/// Compatibility entry for existing integrations; the duplicate business
/// overview has been replaced by the ledger inside the shared admin workspace.
class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key, this.repository});
  final AccountsRepository? repository;
  @override
  Widget build(BuildContext context) => AdminHomePage(
    repository: repository,
    initialFinance: true,
    initialPeriod: ReportPeriod.day,
  );
}
