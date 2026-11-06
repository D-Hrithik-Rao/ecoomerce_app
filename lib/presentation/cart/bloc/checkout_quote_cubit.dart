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
    CheckoutQuote quote;
    try {
      quote = await repository.getQuote(subtotal);
    } catch (_) {
      // Same fallback as the order: default fees, the rules decide on COD.
      quote = CheckoutQuote.fromDocuments(subtotal, codKnown: false);
    }
    if (!isClosed) emit(quote);
  }
}
