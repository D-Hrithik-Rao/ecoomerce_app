import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The shell's [AdminNavCubit], or null when [context] is not below the admin
/// shell (e.g. a page pushed on the root navigator without it).
AdminNavCubit ? maybeAdminNav(BuildContext context) {
  try {
    return context.read<AdminNavCubit>();
  } on ProviderNotFoundException {
    return null;
  }
}
