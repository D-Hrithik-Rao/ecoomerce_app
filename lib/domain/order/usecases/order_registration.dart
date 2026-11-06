import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/domain/order/repository/order.dart';
import 'package:babli_fashion/service_locator.dart';

class OrderRegistrationUseCase implements UseCase<Either,OrderRegistrationReq> {
  @override
  Future<Either> call({OrderRegistrationReq ? params}) async {
    return sl<OrderRepository>().orderRegistration(params!);
  }

}