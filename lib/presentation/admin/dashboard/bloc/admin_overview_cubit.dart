import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_overview_state.dart';

class AdminOverviewCubit extends Cubit<AdminOverviewState> {
  AdminOverviewCubit() : super(AdminOverviewLoading());

  static const _loadError = 'Could not load the store overview. Check your connection and try again.';

  /// Only the latest request may update the state.
  int _request = 0;

  /// Loads the overview metrics. While metrics are on screen they stay
  /// visible during the reload, and a failure is returned (for a snackbar)
  /// instead of replacing them. Returns null otherwise.
  Future<String ?> load() async {
    var request = ++_request;
    if (state is AdminOverviewFailure) emit(AdminOverviewLoading());

    Either<String, DashboardStatsEntity> result;
    try {
      result = await sl<GetDashboardStatsUseCase>().call();
    } catch (_) {
      result = const Left(_loadError);
    }
    if (isClosed || request != _request) return null;

    return result.fold<String ?>(
      (error) {
        if (state is AdminOverviewLoaded) return error;
        emit(AdminOverviewFailure(errorMessage: error));
        return null;
      },
      (stats) {
        emit(AdminOverviewLoaded(stats: stats));
        return null;
      },
    );
  }
}
