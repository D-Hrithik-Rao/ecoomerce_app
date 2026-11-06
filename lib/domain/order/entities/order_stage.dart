/// Fulfilment status of an order, stored as the top-level `status` field of an
/// order document by admins and the backend. Customers never write it.
enum OrderStage {
  placed,
  confirmed,
  shipped,
  delivered,
  cancelled;

  static OrderStage ? tryParse(Object ? value) {
    for (var stage in OrderStage.values) {
      if (stage.name == value) return stage;
    }
    return null;
  }

  /// The value stored in Firestore.
  String get value => name;

  /// Title used in the customer-facing `orderStatus` timeline.
  String get title {
    switch (this) {
      case OrderStage.placed:
        return 'Order Placed';
      case OrderStage.confirmed:
        return 'Order Confirmed';
      case OrderStage.shipped:
        return 'Shipped';
      case OrderStage.delivered:
        return 'Delivered';
      case OrderStage.cancelled:
        return 'Cancelled';
    }
  }

  /// Short label for chips and filters.
  String get label {
    switch (this) {
      case OrderStage.placed:
        return 'Placed';
      case OrderStage.confirmed:
        return 'Confirmed';
      case OrderStage.shipped:
        return 'Shipped';
      case OrderStage.delivered:
        return 'Delivered';
      case OrderStage.cancelled:
        return 'Cancelled';
    }
  }

  /// Still being fulfilled (counts as "pending" on the dashboard).
  bool get isOpen =>
    this == OrderStage.placed || this == OrderStage.confirmed || this == OrderStage.shipped;

  bool get isTerminal => this == OrderStage.delivered || this == OrderStage.cancelled;
}
