import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:flutter/material.dart';

import 'branding_preview.dart';

/// Text controllers of the business profile form (create and edit).
class BusinessFormControllers {
  final businessId = TextEditingController();
  final name = TextEditingController();
  final legalName = TextEditingController();
  final gstin = TextEditingController();
  final contactName = TextEditingController();
  final contactEmail = TextEditingController();
  final contactPhone = TextEditingController();
  final line1 = TextEditingController();
  final line2 = TextEditingController();
  final city = TextEditingController();
  final state = TextEditingController();
  final stateCode = TextEditingController();
  final pin = TextEditingController();
  final logoUrl = TextEditingController();
  final primaryColor = TextEditingController();
  final tenantId = TextEditingController();
  final androidAppId = TextEditingController();

  List<TextEditingController> get _all => [
    businessId, name, legalName, gstin, contactName, contactEmail, contactPhone,
    line1, line2, city, state, stateCode, pin, logoUrl, primaryColor, tenantId, androidAppId,
  ];

  void load(String id, BusinessProfile p) {
    businessId.text = id;
    name.text = p.name;
    legalName.text = p.legalName;
    gstin.text = p.gstin;
    contactName.text = p.contact.name;
    contactEmail.text = p.contact.email;
    contactPhone.text = p.contact.phone;
    line1.text = p.address.line1;
    line2.text = p.address.line2;
    city.text = p.address.city;
    state.text = p.address.state;
    stateCode.text = p.address.stateCode;
    pin.text = p.address.pin;
    logoUrl.text = p.logoUrl;
    primaryColor.text = p.primaryColor;
    tenantId.text = p.tenantId;
    androidAppId.text = p.androidAppId;
  }

  BusinessProfile toProfile() => BusinessProfile(
    name: name.text.trim(),
    legalName: legalName.text.trim(),
    gstin: gstin.text.trim().toUpperCase(),
    contact: ContactInfo(name: contactName.text.trim(), email: contactEmail.text.trim(), phone: contactPhone.text.trim()),
    address: PostalAddress(
      line1: line1.text.trim(),
      line2: line2.text.trim(),
      city: city.text.trim(),
      state: state.text.trim(),
      stateCode: stateCode.text.trim(),
      pin: pin.text.trim(),
    ),
    logoUrl: logoUrl.text.trim(),
    primaryColor: primaryColor.text.trim(),
    tenantId: tenantId.text.trim(),
    androidAppId: androidAppId.text.trim(),
  );

  void dispose() {
    for (var c in _all) {
      c.dispose();
    }
  }
}

/// The profile sections of the business form. Validation mirrors the
/// rules; the tenant check uses [otherBusinesses].
class BusinessProfileFields extends StatefulWidget {
  final BusinessFormControllers controllers;
  final bool creating;
  final List<BusinessRecord> otherBusinesses;

  const BusinessProfileFields({
    required this.controllers,
    required this.creating,
    required this.otherBusinesses,
    super.key
  });

  @override
  State<BusinessProfileFields> createState() => _BusinessProfileFieldsState();
}

class _BusinessProfileFieldsState extends State<BusinessProfileFields> {
  BusinessFormControllers get c => widget.controllers;

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var tenant = BusinessRules.tenantCheck(
      businessId: c.businessId.text.trim(),
      tenantId: c.tenantId.text,
      others: widget.otherBusinesses,
    );

    Widget field(TextEditingController controller, String label, {
      String ? Function(String ?) ? validator,
      String ? helper,
      TextInputType ? keyboard,
      Key ? key,
      bool refresh = false,
      bool enabled = true,
    }) {
      return TextFormField(
        key: key,
        controller: controller,
        enabled: enabled,
        keyboardType: keyboard,
        decoration: InputDecoration(labelText: label, helperText: helper),
        validator: validator,
        onChanged: refresh ? (_) => _refresh() : null,
      );
    }

    Widget pair(Widget a, Widget b) => LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 560) return Column(children: [a, const SizedBox(height: 12), b]);
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ]);
    });

    const gap = SizedBox(height: 12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSection(
          title: 'Business',
          child: Column(children: [
            field(c.businessId, 'Business id', key: const ValueKey('field-bid'), enabled: widget.creating, refresh: true,
              helper: widget.creating
                ? 'Lower-case letters, digits and hyphens, e.g. "acme-fashion". It cannot be changed later.'
                : 'Fixed when the business was created.',
              validator: widget.creating ? BusinessRules.businessId : null),
            gap,
            pair(
              field(c.name, 'Store name', key: const ValueKey('field-name'), refresh: true,
                validator: (v) => BusinessRules.requiredText(v, 'store name')),
              field(c.legalName, 'Legal name', validator: (v) => BusinessRules.maxLength(v, 200)),
            ),
            gap,
            field(c.gstin, 'GSTIN (optional)', validator: BusinessRules.gstin),
          ]),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Contact',
          child: Column(children: [
            field(c.contactName, 'Contact person', validator: (v) => BusinessRules.maxLength(v, 200)),
            gap,
            pair(
              field(c.contactEmail, 'Email', keyboard: TextInputType.emailAddress, validator: BusinessRules.optionalEmail,
                helper: 'Also shown to shoppers as the support email (unless the store admin set another one in Settings).'),
              field(c.contactPhone, 'Phone', keyboard: TextInputType.phone, validator: BusinessRules.optionalPhone,
                helper: 'Used for WhatsApp reminders (with country code, or 10 digits for India).'),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Address',
          child: Column(children: [
            field(c.line1, 'Address line 1', validator: (v) => BusinessRules.maxLength(v, 200)),
            gap,
            field(c.line2, 'Address line 2', validator: (v) => BusinessRules.maxLength(v, 200)),
            gap,
            pair(
              field(c.city, 'City', validator: (v) => BusinessRules.maxLength(v, 100)),
              field(c.state, 'State', validator: (v) => BusinessRules.maxLength(v, 100)),
            ),
            gap,
            pair(
              field(c.stateCode, 'State code (GST, e.g. 27)', validator: (v) => BusinessRules.maxLength(v, 4)),
              field(c.pin, 'PIN code', keyboard: TextInputType.number, validator: (v) => BusinessRules.maxLength(v, 12)),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Branding',
          child: LayoutBuilder(builder: (context, constraints) {
            var fields = Column(children: [
              field(c.logoUrl, 'Logo URL (https)', key: const ValueKey('field-logo'), refresh: true,
                validator: BusinessRules.optionalHttpsUrl,
                helper: 'Upload the logo to Cloudinary (folder businesses/<id>/) and paste its https link.'),
              gap,
              field(c.primaryColor, 'Primary color', key: const ValueKey('field-color'), refresh: true,
                validator: BusinessRules.optionalColor, helper: '#RRGGBB, e.g. #E91E63'),
            ]);
            var preview = BrandingPreview(name: c.name.text, logoUrl: c.logoUrl.text, primaryColor: c.primaryColor.text);
            if (constraints.maxWidth < 640) return Column(children: [fields, gap, preview]);
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: fields),
              const SizedBox(width: 16),
              SizedBox(width: 280, child: preview),
            ]);
          }),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Accounts and app',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const AdminNotice(
              message: 'Each business except Babli needs its own Identity Platform tenant so its shoppers have '
                'separate accounts. Create one on your computer with\n'
                'node tool/admin/admin.js tenant create <business-id> --project <project-id>\n'
                '(or in the Google Cloud console) and paste the tenant id here. The free plan allows only 2 tenants; '
                'the empty tenant id (project pool) is reserved for "babli".',
            ),
            gap,
            field(c.tenantId, 'Tenant id', key: const ValueKey('field-tenant'), refresh: true,
              helper: widget.creating ? null : 'Changing it moves sign-in to another account pool; existing shopper accounts do not move.',
              validator: (_) => tenant.error),
            if (tenant.error == null && tenant.warning != null) ...[
              gap,
              AdminNotice(message: tenant.warning!, icon: Icons.warning_amber_rounded, color: palette.warning),
            ],
            gap,
            field(c.androidAppId, 'Android application id (optional)', validator: BusinessRules.optionalAndroidId,
              helper: 'e.g. com.yourplatform.acme. Used in businesses/<id>.json for the build script.'),
          ]),
        ),
      ],
    );
  }
}
