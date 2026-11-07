import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'settings_tile.dart';

/// Settings → About: the store, its contact, and the platform's copyright
/// line ("© … · Powered by …").
class AboutTile extends StatelessWidget {
  const AboutTile({super.key});

  @override
  Widget build(BuildContext context) {
    return BrandingBuilder(
      builder: (context, branding) => SettingsTile(
        icon: Icons.info_outline_rounded,
        title: 'About',
        subtitle: branding.footerText,
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AboutStoreDialog(branding: branding),
        ),
      ),
    );
  }
}

class AboutStoreDialog extends StatelessWidget {
  final BrandingEntity branding;

  const AboutStoreDialog({required this.branding, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var contact = branding.storeContact;
    var links = [
      if (branding.termsUrl.isNotEmpty) ('Terms', branding.termsUrl),
      if (branding.privacyUrl.isNotEmpty) ('Privacy', branding.privacyUrl),
    ];
    return AlertDialog(
      title: Text(branding.businessName),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (contact.isNotEmpty) ...[
              Text('Contact', style: TextStyle(color: palette.textMuted, fontSize: 12)),
              const SizedBox(height: 2),
              SelectableText(contact, style: TextStyle(color: palette.textPrimary)),
              const SizedBox(height: 16),
            ],
            Text(branding.footerText, style: TextStyle(color: palette.textMuted, fontSize: 13, height: 1.4)),
            if (links.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var link in links)
                    TextButton(
                      onPressed: () => _open(context, link.$2),
                      child: Text(link.$1),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }

  /// Opens [url] in the browser; says so when that is not possible.
  static Future<void> _open(BuildContext context, String url) async {
    var messenger = ScaffoldMessenger.maybeOf(context);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger?.showSnackBar(const SnackBar(content: Text('Could not open the link.'), behavior: SnackBarBehavior.floating));
    }
  }
}
