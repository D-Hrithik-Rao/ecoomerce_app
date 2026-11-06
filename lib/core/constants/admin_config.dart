class AdminConfig {

  /// Region the admin Cloud Functions are deployed to. Must match `REGION`
  /// in functions/src/config.ts.
  static const functionsRegion = 'us-central1';

  /// Tracked stock at or below this value is reported as low.
  static const lowStockThreshold = 5;

  /// Number of recent orders/products on the dashboard overview.
  static const overviewListSize = 5;
}
