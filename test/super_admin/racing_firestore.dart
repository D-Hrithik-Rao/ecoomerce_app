import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// Decides whether the server would refuse an update of [path] from
/// [current] with [data] (a stand-in for one `firestore.rules` condition).
/// Returns a reason to refuse, or null to accept.
typedef UpdateGuard = String ? Function(String path, Map<String, dynamic> ? current, Map<String, dynamic> data);

/// A [FakeFirebaseFirestore] wrapper that behaves like the client SDKs where
/// it matters for races (fake_cloud_firestore runs transactions without any
/// conflict check):
///
/// - [onNextCommit] runs once, right before the next batch or transaction
///   commit: another device's write landing between our read and our write.
/// - Transactions are optimistic: at commit, every document read through the
///   transaction must still hold what was read, otherwise the handler runs
///   again (up to `maxAttempts`), as on Android, iOS and the web.
/// - [guard] can refuse updates the way a rule would (permission-denied).
class RacingFirestore implements FirebaseFirestore {
  final FakeFirebaseFirestore inner;
  Future<void> Function() ? onNextCommit;
  UpdateGuard ? guard;
  int transactionAttempts = 0;

  RacingFirestore(this.inner);

  @override
  DocumentReference<Map<String, dynamic>> doc(String documentPath) => inner.doc(documentPath);

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => inner.collection(collectionPath);

  @override
  WriteBatch batch() => _RacingBatch(this);

  Future<void> _beforeCommit() async {
    var hook = onNextCommit;
    onNextCommit = null;
    if (hook != null) await hook();
  }

  Future<void> _checkGuard(List<_Write> writes) async {
    var g = guard;
    if (g == null) return;
    for (var w in writes.where((w) => w.kind == _Kind.update)) {
      var current = (await inner.doc(w.path).get()).data();
      var refusal = g(w.path, current, w.data!);
      if (refusal != null) {
        throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied', message: refusal);
      }
    }
  }

  Future<void> _apply(List<_Write> writes) async {
    var batch = inner.batch();
    for (var w in writes) {
      var ref = inner.doc(w.path);
      switch (w.kind) {
        case _Kind.set:
          batch.set(ref, w.data!);
          break;
        case _Kind.update:
          batch.update(ref, w.data!);
          break;
        case _Kind.delete:
          batch.delete(ref);
          break;
      }
    }
    await batch.commit();
  }

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    for (var attempt = 1; ; attempt++) {
      transactionAttempts++;
      var tx = _RacingTransaction(inner);
      var result = await transactionHandler(tx);
      await _beforeCommit();
      var stale = false;
      for (var read in tx.reads.entries) {
        var now = (await inner.doc(read.key).get()).data();
        if ('$now' != read.value) stale = true;
      }
      if (stale) {
        if (attempt >= maxAttempts) {
          throw FirebaseException(plugin: 'cloud_firestore', code: 'aborted', message: 'Transaction contention');
        }
        continue;
      }
      await _checkGuard(tx.writes);
      await _apply(tx.writes);
      return result;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

enum _Kind { set, update, delete }

class _Write {
  final _Kind kind;
  final String path;
  final Map<String, dynamic> ? data;
  const _Write(this.kind, this.path, this.data);
}

class _RacingBatch implements WriteBatch {
  final RacingFirestore _db;
  final _writes = <_Write>[];

  _RacingBatch(this._db);

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions ? options]) =>
    _writes.add(_Write(_Kind.set, document.path, Map<String, dynamic>.from(data as Map)));

  @override
  void update<T>(DocumentReference<T> document, T data) =>
    _writes.add(_Write(_Kind.update, document.path, Map<String, dynamic>.from(data as Map)));

  @override
  void delete(DocumentReference document) => _writes.add(_Write(_Kind.delete, document.path, null));

  @override
  Future<void> commit() async {
    await _db._beforeCommit();
    await _db._checkGuard(_writes);
    await _db._apply(_writes);
  }
}

class _RacingTransaction implements Transaction {
  final FakeFirebaseFirestore _inner;
  final reads = <String, String>{};
  final writes = <_Write>[];

  _RacingTransaction(this._inner);

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> documentReference) async {
    if (writes.isNotEmpty) throw StateError('Transactions need all reads before the writes');
    var snap = await _inner.doc(documentReference.path).get();
    reads[documentReference.path] = '${snap.data()}';
    return snap as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(DocumentReference<T> documentReference, T data, [SetOptions ? options]) {
    writes.add(_Write(_Kind.set, documentReference.path, Map<String, dynamic>.from(data as Map)));
    return this;
  }

  @override
  Transaction update(DocumentReference documentReference, Map<Object, Object?> data) {
    writes.add(_Write(_Kind.update, documentReference.path, data.map((k, v) => MapEntry('$k', v))));
    return this;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    writes.add(_Write(_Kind.delete, documentReference.path, null));
    return this;
  }
}
