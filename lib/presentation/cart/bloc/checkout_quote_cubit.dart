import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/di/locator.dart';
import '../../../domain/business/repository/business_repositories.dart';
import '../../../domain/order/entities/checkout_quote.dart';

/// The checkout quote (fees, total, cash on delivery) for an item subtotal;
/// null while it loads.
class CheckoutQuoteCubit extends Cubit<CheckoutQuote ?> {
  final CheckoutRepository ? _repository;

  CheckoutQuoteCubit({CheckoutRepository ? repository})
    : _repository = repository,
      super(null);

  Future<void> load(double subtotal) async {
    var repository = _repository ?? sl<CheckoutRepository>();
    if (state != null && !isClosed) emit(null);
    CheckoutQuote quote;
    try {
      quote = await repository.getQuote(subtotal);
    } catch (_) {
      // Unknown fees: Place Order stays disabled until a retry works.
      quote = CheckoutQuote.fromDocuments(subtotal, storeKnown: false, codKnown: false);
    }
    if (!isClosed) emit(quote);
  }
}
