
import 'dart:async';
import 'dart:math';

import 'fidel_api.dart';

// -----------------------------
// FieldValue
// -----------------------------

class FieldValue {
  final String _type;

  const FieldValue._(this._type);

  static FieldValue serverTimestamp() {
    return const FieldValue._('serverTimestamp');
  }

  static FieldValue delete() {
    return const FieldValue._('delete');
  }

  Map<String, dynamic> toJson() {
    return {'__fidelFieldValue': _type};
  }
}

// -----------------------------
// SetOptions
// -----------------------------

class SetOptions {
  final bool merge;

  const SetOptions({this.merge = false});
}

// -----------------------------
// Timestamp
// -----------------------------

class Timestamp implements Comparable<Timestamp> {
  final int seconds;
  final int nanoseconds;

  const Timestamp(this.seconds, this.nanoseconds);

  factory Timestamp.fromDate(DateTime date) {
    final milliseconds = date.millisecondsSinceEpoch;

    return Timestamp(
      milliseconds ~/ 1000,
      (milliseconds % 1000) * 1000000,
    );
  }

  factory Timestamp.now() {
    return Timestamp.fromDate(DateTime.now());
  }

  factory Timestamp.fromMillisecondsSinceEpoch(int milliseconds) {
    return Timestamp(
      milliseconds ~/ 1000,
      (milliseconds % 1000) * 1000000,
    );
  }

  DateTime toDate() {
    return DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000 + nanoseconds ~/ 1000000,
    );
  }

  int get millisecondsSinceEpoch =>
      seconds * 1000 + nanoseconds ~/ 1000000;

  @override
  int compareTo(Timestamp other) {
    final result = seconds.compareTo(other.seconds);
    if (result != 0) return result;
    return nanoseconds.compareTo(other.nanoseconds);
  }

  @override
  String toString() => toDate().toIso8601String();
}

// -----------------------------
// تبدیل اطلاعات
// -----------------------------

dynamic _decodeValue(dynamic value) {
  if (value is List) {
    return value.map(_decodeValue).toList();
  }

  if (value is Map) {
    if (value.containsKey('_seconds') &&
        value.containsKey('_nanoseconds')) {
      final seconds = value['_seconds'];
      final nanoseconds = value['_nanoseconds'];

      if (seconds is num && nanoseconds is num) {
        return Timestamp(
          seconds.toInt(),
          nanoseconds.toInt(),
        );
      }
    }

    return value.map(
      (key, item) => MapEntry(
        key.toString(),
        _decodeValue(item),
      ),
    );
  }

  return value;
}

dynamic _encodeValue(dynamic value) {
  if (value is FieldValue) {
    return value.toJson();
  }

  if (value is Timestamp) {
    return {
      '_seconds': value.seconds,
      '_nanoseconds': value.nanoseconds,
    };
  }

  if (value is DateTime) {
    return value.toIso8601String();
  }

  if (value is List) {
    return value.map(_encodeValue).toList();
  }

  if (value is Map) {
    return value.map(
      (key, item) => MapEntry(
        key.toString(),
        _encodeValue(item),
      ),
    );
  }

  return value;
}

Map<String, dynamic> _decodeMap(Map<String, dynamic> data) {
  return Map<String, dynamic>.from(
    _decodeValue(data) as Map,
  );
}

Map<String, dynamic> _encodeMap(Map<String, dynamic> data) {
  return Map<String, dynamic>.from(
    _encodeValue(data) as Map,
  );
}

// -----------------------------
// DocumentSnapshot
// -----------------------------

class DocumentSnapshot<T> {
  final String id;
  final DocumentReference<T> reference;
  final Map<String, dynamic>? _data;

  const DocumentSnapshot({
    required this.id,
    required this.reference,
    required Map<String, dynamic>? data,
  }) : _data = data;

  bool get exists => _data != null;

  Map<String, dynamic>? data() {
    if (_data == null) return null;
    return Map<String, dynamic>.from(_data);
  }

  dynamic get(String field) {
    if (_data == null) {
      throw StateError('سند وجود ندارد.');
    }

    if (!_data.containsKey(field)) {
      throw StateError('فیلد $field وجود ندارد.');
    }

    return _data[field];
  }
}

// -----------------------------
// QueryDocumentSnapshot
// -----------------------------

class QueryDocumentSnapshot<T> extends DocumentSnapshot<T> {
  const QueryDocumentSnapshot({
    required super.id,
    required super.reference,
    required super.data,
  });

  @override
  Map<String, dynamic> data() => super.data()!;
}

// -----------------------------
// QuerySnapshot
// -----------------------------

class QuerySnapshot<T> {
  final List<QueryDocumentSnapshot<T>> docs;

  const QuerySnapshot(this.docs);

  int get size => docs.length;

  bool get isEmpty => docs.isEmpty;

  bool get isNotEmpty => docs.isNotEmpty;

  List<QueryDocumentSnapshot<T>> getDocChanges() => docs;
}

// -----------------------------
// DocumentReference
// -----------------------------

class DocumentReference<T> {
  final String collectionName;
  final String id;

  DocumentReference(this.collectionName, this.id);

  final FidelApi _api = FidelApi.instance;

  String get path => '$collectionName/$id';

  Future<DocumentSnapshot<T>> get() async {
    try {
      final data = await _api.getDocument(
        collectionName,
        id,
      );

      return DocumentSnapshot<T>(
        id: id,
        reference: this,
        data: _decodeMap(data),
      );
    } on FidelApiException catch (e) {
      if (e.statusCode == 404) {
        return DocumentSnapshot<T>(
          id: id,
          reference: this,
          data: null,
        );
      }

      rethrow;
    }
  }

  Stream<DocumentSnapshot<T>> snapshots() async* {
    while (true) {
      yield await get();
      await Future.delayed(const Duration(seconds: 8));
    }
  }

  Future<void> set(
    Map<String, dynamic> data, [
    SetOptions options = const SetOptions(),
  ]) async {
    final encoded = _encodeMap(data);

    if (options.merge) {
      await _api.patchDocument(
        collectionName,
        id,
        encoded,
      );
    } else {
      await _api.putDocument(
        collectionName,
        id,
        encoded,
      );
    }
  }

  Future<void> update(Map<String, dynamic> data) async {
    await _api.patchDocument(
      collectionName,
      id,
      _encodeMap(data),
    );
  }

  Future<void> delete() async {
    await _api.deleteDocument(
      collectionName,
      id,
    );
  }

  CollectionReference<Map<String, dynamic>> collection(
    String name,
  ) {
    throw UnsupportedError(
      'زیرمجموعه موردنظر در سرور فعال نیست.',
    );
  }
}

// -----------------------------
// Query
// -----------------------------

class Query<T> {
  final String collectionName;
  final List<Map<String, dynamic>> _filters;
  final String? _orderField;
  final bool _descending;

  Query(
    this.collectionName, {
    List<Map<String, dynamic>> filters = const [],
    String? orderField,
    bool descending = false,
  })  : _filters = filters,
        _orderField = orderField,
        _descending = descending;

  Query<T> where(
    String field, {
    Object? isEqualTo,
  }) {
    return Query<T>(
      collectionName,
      filters: [
        ..._filters,
        {
          'field': field,
          'value': isEqualTo,
        },
      ],
      orderField: _orderField,
      descending: _descending,
    );
  }

  Query<T> orderBy(
    String field, {
    bool descending = false,
  }) {
    return Query<T>(
      collectionName,
      filters: _filters,
      orderField: field,
      descending: descending,
    );
  }

  Future<QuerySnapshot<T>> get() async {
    final documents = await FidelApi.instance.getCollection(
      collectionName,
    );

    var filtered = documents.where((document) {
      for (final filter in _filters) {
        final field = filter['field'].toString();
        final expected = filter['value'];

        if (document[field] != expected) {
          return false;
        }
      }

      return true;
    }).toList();

    if (_orderField != null) {
      filtered.sort((a, b) {
        final first = a[_orderField];
        final second = b[_orderField];

        int result = 0;

        if (first is Timestamp && second is Timestamp) {
          result = first.compareTo(second);
        } else if (first is num && second is num) {
          result = first.compareTo(second);
        } else {
          result = first.toString().compareTo(
                second.toString(),
              );
        }

        return _descending ? -result : result;
      });
    }

    final docs = filtered.map((data) {
      final id = data['id']?.toString() ?? '';

      return QueryDocumentSnapshot<T>(
        id: id,
        reference: DocumentReference<T>(
          collectionName,
          id,
        ),
        data: _decodeMap(data),
      );
    }).toList();

    return QuerySnapshot<T>(docs);
  }

  Stream<QuerySnapshot<T>> snapshots() async* {
    while (true) {
      yield await get();
      await Future.delayed(const Duration(seconds: 8));
    }
  }
}

// -----------------------------
// CollectionReference
// -----------------------------

class CollectionReference<T> extends Query<T> {
  CollectionReference(String collectionName)
      : super(collectionName);

  DocumentReference<T> doc([String? documentId]) {
    final id = documentId ??
        'fidel_${DateTime.now().microsecondsSinceEpoch}_'
            '${Random.secure().nextInt(999999)}';

    return DocumentReference<T>(
      collectionName,
      id,
    );
  }

  Future<DocumentReference<T>> add(
    Map<String, dynamic> data,
  ) async {
    final result = await FidelApi.instance.createDocument(
      collectionName,
      _encodeMap(data),
    );

    final id = result['id']?.toString();

    if (id == null || id.isEmpty) {
      throw Exception('شناسه سند از سرور دریافت نشد.');
    }

    return DocumentReference<T>(
      collectionName,
      id,
    );
  }
}

// -----------------------------
// WriteBatch
// -----------------------------

class WriteBatch {
  final List<Map<String, dynamic>> _operations = [];

  bool _committed = false;

  void set(
    DocumentReference<Map<String, dynamic>> reference,
    Map<String, dynamic> data, [
    SetOptions options = const SetOptions(),
  ]) {
    if (_committed) {
      throw StateError('این عملیات قبلاً ثبت شده است.');
    }

    _operations.add({
      'type': 'set',
      'collection': reference.collectionName,
      'id': reference.id,
      'data': _encodeMap(data),
      'merge': options.merge,
    });
  }

  void delete(
    DocumentReference<Map<String, dynamic>> reference,
  ) {
    if (_committed) {
      throw StateError('این عملیات قبلاً ثبت شده است.');
    }

    _operations.add({
      'type': 'delete',
      'collection': reference.collectionName,
      'id': reference.id,
    });
  }

  Future<void> commit() async {
    if (_committed) {
      throw StateError('این عملیات قبلاً ثبت شده است.');
    }

    _committed = true;

    if (_operations.isEmpty) return;

    await FidelApi.instance.batch(_operations);
  }
}

// -----------------------------
// FidelFirestore
// -----------------------------

class FidelFirestore {
  FidelFirestore._();

  static final FidelFirestore instance = FidelFirestore._();

  CollectionReference<Map<String, dynamic>> collection(
    String name,
  ) {
    return CollectionReference<Map<String, dynamic>>(name);
  }

  WriteBatch batch() {
    return WriteBatch();
  }
}
