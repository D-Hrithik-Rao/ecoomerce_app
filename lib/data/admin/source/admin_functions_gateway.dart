import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// Names of the admin callable Cloud Functions (see functions/).
class AdminFunctionNames {
  /// {uid, admin: bool} -> {uid, admin}
  static const setAdminRole = 'setAdminRole';

  /// {uid, status: 'active'|'restricted'|'disabled'} -> {uid, status, authDisabled}
  static const setUserAccountStatus = 'setUserAccountStatus';

  /// {uid} -> {uid, authDeleted, profileDeleted, ordersRetained}
  static const deleteUserAccount = 'deleteUserAccount';
}

/// Calls the admin Cloud Functions. The repositories depend on this
/// interface so they can be tested without a deployed backend.
abstract class AdminFunctionsGateway {
  /// Calls the callable function [name] with [data] and returns its result.
  /// Throws [FirebaseFunctionsException] when the call fails (including
  /// `not-found` when the function is not deployed).
  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data);
}

/// [AdminFunctionsGateway] backed by `cloud_functions`. The functions
/// instance (region [AdminConfig.functionsRegion]) is resolved on the first
/// call, so creating the gateway never touches Firebase.
class FirebaseAdminFunctionsGateway implements AdminFunctionsGateway {
  final FirebaseFunctions ? _functions;

  FirebaseAdminFunctionsGateway({FirebaseFunctions ? functions}) : _functions = functions;

  @override
  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) async {
    var functions = _functions ?? FirebaseFunctions.instanceFor(region: AdminConfig.functionsRegion);
    var result = await functions.httpsCallable(name).call<Object?>(data);
    return normalizeResult(result.data);
  }

  /// Callable results arrive as `Map<Object?, Object?>` on mobile; this
  /// returns a `Map<String, dynamic>` (empty for no result, `{'data': value}`
  /// for a non-map result).
  static Map<String, dynamic> normalizeResult(Object ? data) {
    if (data is Map) {
      return data.map<String, dynamic>((key, value) => MapEntry(key.toString(), value));
    }
    return data == null ? <String, dynamic>{} : <String, dynamic>{'data': data};
  }
}
