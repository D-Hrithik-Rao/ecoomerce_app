import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';

abstract class AdminOverviewState {}

class AdminOverviewLoading extends AdminOverviewState {}

class AdminOverviewLoaded extends AdminOverviewState {
  final DashboardStatsEntity stats;
  AdminOverviewLoaded({required this.stats});
}

class AdminOverviewFailure extends AdminOverviewState {
  final String errorMessage;
  AdminOverviewFailure({required this.errorMessage});
}
