// Pure helpers for the multi-business (Spark mode) platform documents:
// collection names, id validation, the tenant display name and the default
// documents a new business and the platform start with.
//
// Shapes follow MULTI_BUSINESS_SPEC.md §0, §1, §3 and §5 (catalog seed).
// Nothing here talks to Firebase.

export const PLATFORM_ADMINS = 'PlatformAdmins';
export const PLATFORM_SETTINGS = 'PlatformSettings';
export const PLATFORM_AUDIT_LOG = 'PlatformAuditLog';
export const INTEGRATION_CATALOG = 'IntegrationCatalog';
export const TENANTS = 'Tenants';
export const BUSINESSES = 'Businesses';
export const MIGRATION_RUNS = 'MigrationRuns';

/** Tenants/{key} for the project-level pool (tenantId ''). */
export const DEFAULT_TENANT_KEY = '_default';
/** Written into createdBy / updatedBy / keyId by the local tools. */
export const TOOL_ACTOR = 'tool';

/** Business id: lower-case slug `[a-z][a-z0-9-]{2,29}` (spec §3.2). */
const BUSINESS_ID = /^[a-z][a-z0-9-]{2,29}$/;
/** Identity Platform tenant display name: 4-20 letters, digits, hyphens, starting with a letter. */
const TENANT_DISPLAY_NAME = /^[A-Za-z][A-Za-z0-9-]{3,19}$/;
/**
 * Identity Platform tenant id (e.g. "babli-x3k9p"): letters, digits and
 * hyphens. A leading digit is allowed because the Auth emulator issues
 * random ids such as "4fQ...".
 */
const TENANT_ID = /^[A-Za-z0-9][A-Za-z0-9-]{0,127}$/;

export function isValidBusinessId(value) {
  return typeof value === 'string' && BUSINESS_ID.test(value);
}

export function isValidTenantDisplayName(value) {
  return typeof value === 'string' && TENANT_DISPLAY_NAME.test(value);
}

export function isValidTenantId(value) {
  return typeof value === 'string' && TENANT_ID.test(value);
}

/**
 * The tenant display name for a business id: the id itself, cut to 20
 * characters, padded with "-shop" when shorter than 4, never ending in "-".
 * "babli" -> "babli", "ab1" -> "ab1-shop", "a-very-long-business-name" -> "a-very-long-business".
 */
export function tenantDisplayName(businessId) {
  if (!isValidBusinessId(businessId)) throw new Error(`"${businessId}" is not a valid business id.`);
  let name = businessId.slice(0, 20).replace(/-+$/, '');
  if (name.length < 4) name = `${name}-shop`.slice(0, 20);
  if (!isValidTenantDisplayName(name)) throw new Error(`Could not derive a tenant display name from "${businessId}".`);
  return name;
}

/** Tenants/{key}: the tenant id, or "_default" for the project pool (''). */
export function tenantKey(tenantId) {
  return tenantId ? tenantId : DEFAULT_TENANT_KEY;
}

/** Placeholder platform branding (spec §1, R10). */
export const DEFAULT_PLATFORM_NAME = 'Your Platform';
export const DEFAULT_COPYRIGHT = '© 2026 Your Platform. All rights reserved.';

/** PlatformSettings/branding (without the server timestamp). */
export function defaultBranding() {
  return {
    platformName: DEFAULT_PLATFORM_NAME,
    logoUrl: '',
    copyrightText: DEFAULT_COPYRIGHT,
    // Empty: the footers then say "Powered by <platformName>" and follow a
    // rename (a seeded text would keep the placeholder name).
    poweredByText: '',
    supportEmail: '',
    supportPhone: '',
    termsUrl: '',
    privacyUrl: '',
    updatedBy: TOOL_ACTOR,
  };
}

/** PlatformSettings/defaults. */
export function defaultPlatformDefaults() {
  return {
    reminderDaysBefore: [30, 15, 7, 1, 0],
    reminderRepeatAfterDays: 7,
    keyExpiryDays: 30,
    defaultShippingFee: 99,
  };
}

/** IntegrationCatalog seed (spec §5, phase 4): id -> document. */
export function integrationCatalog() {
  return {
    cod: {
      name: 'Cash on Delivery', category: 'payment', status: 'available', needsKeys: false,
      description: 'The shopper pays in cash when the order is delivered.',
    },
    razorpay: {
      name: 'Razorpay', category: 'payment', status: 'coming_soon', needsKeys: true,
      description: 'Online payments: cards, UPI, net banking and wallets.',
    },
    shiprocket: {
      name: 'Shiprocket', category: 'shipping', status: 'coming_soon', needsKeys: true,
      description: 'Courier pickup, shipping labels and tracking.',
    },
    unicommerce: {
      name: 'Unicommerce', category: 'oms', status: 'coming_soon', needsKeys: true,
      description: 'Order and inventory management.',
    },
  };
}

/**
 * Businesses/{bid} (spec §3.2) without createdAt / updatedAt, which the
 * caller adds as server timestamps.
 */
export function businessDoc({ businessId, name, tenantId = '', androidAppId = '' }) {
  return {
    businessId,
    name,
    legalName: '',
    gstin: '',
    contact: { name: '', email: '', phone: '' },
    address: { line1: '', line2: '', city: '', state: '', stateCode: '', pin: '' },
    branding: { logoUrl: '', primaryColor: '' },
    tenantId,
    appIds: { android: androidAppId },
    status: 'active',
    lockMode: '',
    lockReason: '',
    amc: { currentPeriodId: '', endDate: '', paymentStatus: '', state: 'none' },
    createdBy: TOOL_ACTOR,
    updatedBy: TOOL_ACTOR,
  };
}

/** Businesses/{bid}/Public/profile, mirrored from the business doc. */
export function publicProfile(business) {
  return {
    name: business.name,
    logoUrl: business.branding?.logoUrl ?? '',
    primaryColor: business.branding?.primaryColor ?? '',
    status: business.status,
    lockMode: business.lockMode,
    supportEmail: business.contact?.email ?? '',
    supportPhone: business.contact?.phone ?? '',
  };
}

/** Businesses/{bid}/Settings/store (without updatedAt). */
export function storeSettings({ shippingFee = 99, freeShippingAbove = null } = {}) {
  return {
    shippingFee,
    freeShippingAbove,
    contactEmail: '',
    contactPhone: '',
    updatedBy: TOOL_ACTOR,
  };
}

/** Businesses/{bid}/Integrations/cod (without updatedAt). */
export function codIntegration({ allowed = true, enabled = true, keysManagedBy = 'admin' } = {}) {
  return {
    providerId: 'cod',
    allowed,
    keysManagedBy,
    enabled: allowed && enabled,
    settings: { extraCharge: 0, maxOrderValue: null },
    status: allowed && enabled ? 'on' : 'off',
    updatedBy: TOOL_ACTOR,
  };
}

/** Businesses/{bid}/Admins/{uid} for an admin created by a tool (without activatedAt). */
export function adminRegistryDoc({ uid, email, name, keyId }) {
  return { uid, email: email ?? '', name: name ?? '', keyId, status: 'active' };
}

/** "Asha Rao" from a Users profile, or ''. */
export function profileName(profile) {
  return [profile?.firstName, profile?.lastName].filter((part) => typeof part === 'string' && part.trim()).join(' ').trim();
}
