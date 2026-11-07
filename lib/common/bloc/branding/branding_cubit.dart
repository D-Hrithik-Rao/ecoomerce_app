import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/di/locator.dart';
import '../../../domain/business/entities/branding.dart';
import '../../../domain/business/repository/business_repositories.dart';

/// Platform and business branding for the whole store app: names, logos,
/// contacts and the copyright line (`PlatformSettings/branding`,
/// `Businesses/{bid}/Public/profile`, `Settings/store`).
///
/// Starts with [BrandingEntity.defaults] (the placeholder texts; Babli's
/// artwork only in the Babli build), then the copy last read on this
/// device, and keeps the last values when nothing can be read, so
/// offline starts and tests always have something to show. main.dart
/// provides one cubit above the MaterialApp and loads it at startup.
class BrandingCubit extends Cubit<BrandingEntity> {
  final BrandingRepository ? _repository;

  BrandingCubit({BrandingRepository ? repository})
    : _repository = repository,
      super(BrandingEntity.defaults);

  /// Loads the branding; failures keep the current values. The first load
  /// shows the copy last read on this device at once, so an offline or slow
  /// start does not show the placeholders first. Call again after a change
  /// (store settings saved, "Refresh access").
  Future<void> load() async {
    var repository = _repository ?? (sl.isRegistered<BrandingRepository>() ? sl<BrandingRepository>() : null);
    if (repository == null) return;
    if (identical(state, BrandingEntity.defaults)) {
      try {
        var cached = await repository.getCachedBranding();
        if (cached != null && !isClosed && identical(state, BrandingEntity.defaults)) emit(cached);
      } catch (_) {
        // No cached copy.
      }
    }
    try {
      var branding = await repository.getBranding();
      if (!isClosed) emit(branding);
    } catch (_) {
      // Keep the defaults.
    }
  }

  /// The cubit above [context], or null (e.g. a screen tested on its own).
  static BrandingCubit ? maybeOf(BuildContext context) {
    try {
      return BlocProvider.of<BrandingCubit>(context);
    } catch (_) {
      return null;
    }
  }

  /// The current branding above [context], or the defaults.
  static BrandingEntity current(BuildContext context) => maybeOf(context)?.state ?? BrandingEntity.defaults;
}

/// Rebuilds with the app's branding; uses the defaults when no
/// [BrandingCubit] is provided above it.
class BrandingBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, BrandingEntity branding) builder;

  const BrandingBuilder({required this.builder, super.key});

  @override
  Widget build(BuildContext context) {
    var cubit = BrandingCubit.maybeOf(context);
    if (cubit == null) return builder(context, BrandingEntity.defaults);
    return BlocBuilder<BrandingCubit, BrandingEntity>(bloc: cubit, builder: builder);
  }
}
