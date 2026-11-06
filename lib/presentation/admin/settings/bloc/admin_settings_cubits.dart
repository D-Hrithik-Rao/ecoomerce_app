import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/locator.dart';
import '../../../../domain/business/entities/amc.dart';
import '../../../../domain/business/entities/integration.dart';
import '../../../../domain/business/entities/store_settings.dart';
import '../../../../domain/business/repository/business_repositories.dart';

/// Loaded data of an admin Settings section, the last load error, and
/// whether a save is running.
class SettingsSectionState<T> {
  final T ? data;
  final String ? error;
  final bool loading;
  final bool saving;

  const SettingsSectionState({this.data, this.error, this.loading = false, this.saving = false});

  const SettingsSectionState.loading() : this(loading: true);

  SettingsSectionState<T> copyWith({T ? data, bool ? saving}) =>
    SettingsSectionState(data: data ?? this.data, saving: saving ?? this.saving);
}

AdminSettingsRepository _repository(AdminSettingsRepository ? injected) => injected ?? sl<AdminSettingsRepository>();

/// Settings → Store: shipping fee, free-shipping threshold, contacts.
class StoreSettingsCubit extends Cubit<SettingsSectionState<StoreSettingsEntity>> {
  final AdminSettingsRepository ? _injected;

  StoreSettingsCubit({AdminSettingsRepository ? repository})
    : _injected = repository,
      super(const SettingsSectionState.loading());

  Future<void> load() async {
    emit(const SettingsSectionState.loading());
    var result = await _repository(_injected).getStoreSettings();
    if (isClosed) return;
    result.fold(
      (error) => emit(SettingsSectionState(error: error)),
      (settings) => emit(SettingsSectionState(data: settings)),
    );
  }

  /// Saves [settings]; returns the error message or null.
  Future<String ?> save(StoreSettingsEntity settings) async {
    emit(state.copyWith(saving: true));
    var result = await _repository(_injected).saveStoreSettings(settings);
    if (isClosed) return null;
    return result.fold(
      (error) {
        emit(state.copyWith(saving: false));
        return error;
      },
      (saved) {
        emit(SettingsSectionState(data: saved));
        return null;
      },
    );
  }
}

/// Settings → Payments & Shipping: the providers this business may use.
class IntegrationsCubit extends Cubit<SettingsSectionState<List<IntegrationEntity>>> {
  final AdminSettingsRepository ? _injected;

  IntegrationsCubit({AdminSettingsRepository ? repository})
    : _injected = repository,
      super(const SettingsSectionState.loading());

  Future<void> load() async {
    emit(const SettingsSectionState.loading());
    var result = await _repository(_injected).getIntegrations();
    if (isClosed) return;
    result.fold(
      (error) => emit(SettingsSectionState(error: error)),
      (list) => emit(SettingsSectionState(data: list)),
    );
  }

  /// Saves [integration] (switch and settings); returns the error message
  /// or null.
  Future<String ?> save(IntegrationEntity integration) async {
    emit(state.copyWith(saving: true));
    var result = await _repository(_injected).saveIntegration(integration);
    if (isClosed) return null;
    return result.fold(
      (error) {
        emit(state.copyWith(saving: false));
        return error;
      },
      (saved) {
        var list = [
          for (var item in state.data ?? const <IntegrationEntity>[])
            item.providerId == saved.providerId ? saved : item,
        ];
        emit(SettingsSectionState(data: list));
        return null;
      },
    );
  }
}

/// Settings → AMC, and the AMC banner of the admin shell.
class AmcCubit extends Cubit<SettingsSectionState<AmcOverview>> {
  final AdminSettingsRepository ? _injected;

  AmcCubit({AdminSettingsRepository ? repository})
    : _injected = repository,
      super(const SettingsSectionState.loading());

  Future<void> load() async {
    emit(const SettingsSectionState.loading());
    try {
      var result = await _repository(_injected).getAmc();
      if (isClosed) return;
      result.fold(
        (error) => emit(SettingsSectionState(error: error)),
        (overview) => emit(SettingsSectionState(data: overview)),
      );
    } catch (e) {
      if (!isClosed) emit(SettingsSectionState(error: e.toString()));
    }
  }
}
