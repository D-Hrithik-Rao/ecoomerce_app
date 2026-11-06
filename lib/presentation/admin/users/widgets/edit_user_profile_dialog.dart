import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/user_profile_editor_cubit.dart';
import '../bloc/user_profile_editor_state.dart';
import 'user_section_note.dart';

/// Lets the admin edit [user]'s name, gender and age. Completes with the
/// saved user, or null when the admin cancels.
Future<AdminUserEntity ?> showEditUserProfileDialog(BuildContext context, AdminUserEntity user) {
  return showDialog<AdminUserEntity>(
    context: context,
    barrierDismissible: false,
    builder: (context) => BlocProvider(
      create: (context) => UserProfileEditorCubit(userId: user.userId)..loadAgeOptions(),
      child: _EditUserProfileDialog(user: user),
    ),
  );
}

class _EditUserProfileDialog extends StatefulWidget {
  final AdminUserEntity user;
  const _EditUserProfileDialog({required this.user});

  @override
  State<_EditUserProfileDialog> createState() => _EditUserProfileDialogState();
}

class _EditUserProfileDialogState extends State<_EditUserProfileDialog> {
  /// Matches the limit of [UpdateUserProfileUseCase].
  static const _maxNameLength = 50;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstName;
  late final TextEditingController _lastName;
  int ? _gender;
  String ? _age;

  @override
  void initState() {
    super.initState();
    _firstName = TextEditingController(text: widget.user.firstName.trim());
    _lastName = TextEditingController(text: widget.user.lastName.trim());
    _gender = widget.user.gender;
    _age = widget.user.age;
  }

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    super.dispose();
  }

  bool get _hasChanges {
    var user = widget.user;
    return _firstName.text.trim() != user.firstName.trim() ||
      _lastName.text.trim() != user.lastName.trim() ||
      _gender != user.gender ||
      _age != user.age;
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BlocBuilder<UserProfileEditorCubit, UserProfileEditorState>(
      builder: (context, state) {
        var saving = state.saving;
        return PopScope(
          canPop: !saving,
          child: AdminFormTheme(
            child: AlertDialog(
              title: const Text('Edit profile'),
              scrollable: true,
              content: SizedBox(
                width: 420,
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _nameField(
                        controller: _firstName,
                        label: 'First name',
                        enabled: !saving,
                        action: TextInputAction.next,
                      ),
                      const SizedBox(height: 8),
                      _nameField(
                        controller: _lastName,
                        label: 'Last name',
                        enabled: !saving,
                        action: TextInputAction.done,
                      ),
                      const SizedBox(height: 8),
                      _genderField(saving),
                      const SizedBox(height: 16),
                      _ageField(state, saving),
                      const SizedBox(height: 16),
                      const UserSectionNote(
                        icon: Icons.info_outline_rounded,
                        text: "Gender and age can be changed but not cleared. The email can't be "
                          'changed here: it is managed by Firebase Authentication.',
                      ),
                      if (state.saveError != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded, size: 18, color: palette.danger),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                state.saveError!,
                                style: TextStyle(color: palette.danger, fontSize: 13, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving || !_hasChanges ? null : _save,
                  child: saving
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: palette.textMuted),
                          ),
                          const SizedBox(width: 10),
                          const Text('Saving…'),
                        ],
                      )
                    : const Text('Save'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _nameField({
    required TextEditingController controller,
    required String label,
    required bool enabled,
    required TextInputAction action,
  }) {
    var palette = context.palette;
    return TextFormField(
      controller: controller,
      enabled: enabled,
      maxLength: _maxNameLength,
      textCapitalization: TextCapitalization.words,
      textInputAction: action,
      autocorrect: false,
      cursorColor: palette.primary,
      style: TextStyle(color: palette.textPrimary),
      decoration: _decoration(context, label),
      validator: (value) {
        var text = value?.trim() ?? '';
        if (text.isEmpty) return 'Enter the ${label.toLowerCase()}.';
        if (text.length > _maxNameLength) return 'Use $_maxNameLength characters or fewer.';
        return null;
      },
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _genderField(bool saving) {
    var palette = context.palette;
    return DropdownButtonFormField<int ?>(
      initialValue: _gender,
      isExpanded: true,
      decoration: _decoration(context, 'Gender'),
      // Stands out from the dialog in the dark theme; white in the light one.
      dropdownColor: palette.background,
      iconEnabledColor: palette.iconMuted,
      style: context.textTheme.bodyLarge?.copyWith(color: palette.textPrimary),
      items: [
        // A gender can't be cleared once set (the rules require 1 or 2).
        if (widget.user.gender == null)
          const DropdownMenuItem<int ?>(value: null, child: Text('Not set')),
        const DropdownMenuItem<int ?>(value: 1, child: Text('Men')),
        const DropdownMenuItem<int ?>(value: 2, child: Text('Women')),
      ],
      onChanged: saving ? null : (value) => setState(() => _gender = value),
    );
  }

  Widget _ageField(UserProfileEditorState state, bool saving) {
    var palette = context.palette;
    var current = widget.user.age;
    var options = state.ageOptions;
    var items = <DropdownMenuItem<String ?>>[
      if (current == null)
        const DropdownMenuItem<String ?>(value: null, child: Text('Not set')),
      // Keep the stored value selectable even when it is not in `Ages`.
      if (current != null && !options.contains(current))
        DropdownMenuItem<String ?>(value: current, child: Text('$current (current)')),
      for (var option in options)
        DropdownMenuItem<String ?>(value: option, child: Text(option)),
    ];

    Widget ? status;
    if (state.loadingAges) {
      status = Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: palette.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Loading age ranges…', style: TextStyle(color: palette.textMuted, fontSize: 12)),
          ),
        ],
      );
    } else if (state.agesError != null) {
      status = Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: palette.danger),
          const SizedBox(width: 6),
          Expanded(
            child: Text(state.agesError!, style: TextStyle(color: palette.danger, fontSize: 12)),
          ),
          TextButton(
            onPressed: saving ? null : () => context.read<UserProfileEditorCubit>().loadAgeOptions(),
            child: const Text('Retry'),
          ),
        ],
      );
    } else if (options.isEmpty) {
      status = Text(
        'No age ranges found in the Ages collection.',
        style: TextStyle(color: palette.textMuted, fontSize: 12),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String ?>(
          initialValue: _age,
          isExpanded: true,
          decoration: _decoration(context, 'Age'),
          dropdownColor: palette.background,
          iconEnabledColor: palette.iconMuted,
          menuMaxHeight: 320,
          style: context.textTheme.bodyLarge?.copyWith(color: palette.textPrimary),
          items: items,
          onChanged: saving ? null : (value) => setState(() => _age = value),
        ),
        if (status != null) ...[
          const SizedBox(height: 6),
          status,
        ],
      ],
    );
  }

  Future<void> _save() async {
    var form = _formKey.currentState;
    if (form == null || !form.validate()) return;
    if (!_hasChanges) {
      Navigator.of(context).pop();
      return;
    }
    FocusScope.of(context).unfocus();
    // A null gender or age is only possible while it was never set, and
    // leaves the stored value unchanged.
    var update = UserProfileUpdate(
      firstName: _firstName.text.trim(),
      lastName: _lastName.text.trim(),
      gender: _gender,
      age: _age,
    );
    var result = await context.read<UserProfileEditorCubit>().save(update);
    if (!mounted) return;
    result.fold(
      (_) {},
      (saved) => Navigator.of(context).pop(saved),
    );
  }

  /// Fields stand out from the dialog in both themes (in the dark theme the
  /// dialog uses the same color as the default field fill).
  InputDecoration _decoration(BuildContext context, String label) {
    var palette = context.palette;
    var radius = BorderRadius.circular(8);
    var labelStyle = WidgetStateTextStyle.resolveWith((states) {
      if (states.contains(WidgetState.error)) return TextStyle(color: palette.danger);
      if (states.contains(WidgetState.focused)) return TextStyle(color: palette.textEmphasis);
      return TextStyle(color: palette.textMuted);
    });
    return InputDecoration(
      labelText: label,
      labelStyle: labelStyle,
      floatingLabelStyle: labelStyle,
      filled: true,
      fillColor: context.isDarkMode ? palette.background : palette.secondBackground,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      counterStyle: TextStyle(color: palette.textMuted, fontSize: 12),
      errorStyle: TextStyle(color: palette.danger),
      errorMaxLines: 2,
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      disabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: palette.danger, width: 1.5),
      ),
    );
  }
}
