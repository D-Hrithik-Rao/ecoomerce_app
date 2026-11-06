import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/configs/theme/theme_extensions.dart';
import '../../../domain/business/entities/amc.dart';
import '../helpers/admin_format.dart';
import '../settings/bloc/admin_settings_cubits.dart';

/// The reminder the admin shell shows about the store's AMC: information
/// when it ends within 30 days, a warning once it has ended. Only a
/// reminder: nothing is locked (MULTI_BUSINESS_SPEC.md §1 R4). Hidden while
/// loading, on errors, and while the AMC is fine.
class AmcBanner extends StatelessWidget {
  final DateTime ? today;
  final VoidCallback ? onOpen;

  const AmcBanner({this.today, this.onOpen, super.key});

  /// The banner text for [overview] on [today], or null when none is due.
  static ({bool expired, String message}) ? reminderFor(AmcOverview overview, DateTime today) {
    var state = overview.stateOn(today);
    var end = AmcOverview.parseDate(overview.effectiveEndDate);
    if (end == null) return null;
    var days = overview.daysLeftOn(today) ?? 0;
    var date = AdminFormat.date(end);
    switch (state) {
      case AmcState.expiring:
        var when = days == 0 ? 'today' : 'on $date (in ${AdminFormat.plural(days, 'day')})';
        return (expired: false, message: 'Your AMC expires $when. Renew it to keep your store supported.');
      case AmcState.expired:
        return (expired: true, message: 'Your AMC expired on $date. Contact your platform provider to renew it.');
      case AmcState.ok:
      case AmcState.none:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AmcCubit, SettingsSectionState<AmcOverview>>(
      builder: (context, state) {
        var overview = state.data;
        if (overview == null) return const SizedBox.shrink();
        var reminder = reminderFor(overview, today ?? DateTime.now());
        if (reminder == null) return const SizedBox.shrink();
        var palette = context.palette;
        var tint = reminder.expired ? palette.warning : palette.info;
        return Material(
          key: const ValueKey('amc-banner'),
          color: Color.alphaBlend(tint.withValues(alpha: context.isDarkMode ? 0.22 : 0.12), palette.background),
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(reminder.expired ? Icons.warning_amber_rounded : Icons.info_outline_rounded, color: tint, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      reminder.message,
                      style: TextStyle(color: palette.textPrimary, fontSize: 13, height: 1.3),
                    ),
                  ),
                  if (onOpen != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      'View',
                      style: TextStyle(color: palette.textEmphasis, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
