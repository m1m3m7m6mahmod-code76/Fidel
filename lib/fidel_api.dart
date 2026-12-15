
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class FidelApiException implements Exception {
  final String message;
  final int? statusCode;

  FidelApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class FidelApi {
  FidelApi._();

  static final FidelApi instance = FidelApi._();

  static const String baseUrl = 'https://fidel-api-nph9.onrender.com';

  static const String _idTokenKey = 'fidel_id_token';
  static const String _refreshTokenKey = 'fidel_refresh_token';

  final http.Client _client = http.Client();

  String? _idToken;
  String? _refreshToken;

  bool get isLoggedIn =>
      _idToken != null && _idToken!.isNotEmpty;

  // -----------------------------
  // مقداردهی اولیه
  // -----------------------------

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();

    _idToken = prefs.getString(_idTokenKey);
    _refreshToken = prefs.getString(_refreshTokenKey);
  }

  Future<void> _saveTokens(
    String idToken,
    String refreshToken,
  ) async {
    _idToken = idToken;
    _refreshToken = refreshToken;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(_idTokenKey, idToken);
    await prefs.setString(_refreshTokenKey, refreshToken);
  }

  Future<void> logout() async {
    _idToken = null;
    _refreshToken = null;

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_idTokenKey);
    await prefs.remove(_refreshTokenKey);
  }

  // -----------------------------
  // تبدیل مسیرها
  // -----------------------------

  Uri _uri(String path) {
    return Uri.parse('$baseUrl$path');
  }

  String _segment(String value) {
    return Uri.encodeComponent(value);
  }

  // -----------------------------
  // تبدیل پاسخ سرور
  // -----------------------------

  dynamic _decodeResponse(http.Response response) {
    if (response.bodyBytes.isEmpty) {
      return null;
    }

    final text = utf8.decode(response.bodyBytes);

    try {
      return jsonDecode(text);
    } catch (_) {
      return text;
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    return <String, dynamic>{};
  }

  void _checkResponse(http.Response response, dynamic data) {
    if (response.statusCode >= 200 &&
        response.statusCode < 300) {
      return;
    }

    final map = _asMap(data);

    final message = map['error']?.toString() ??
        map['message']?.toString() ??
        'خطا در ارتباط با سرور';

    throw FidelApiException(
      message,
      statusCode: response.statusCode,
    );
  }

  // -----------------------------
  // تمدید توکن ورود
  // -----------------------------

  Future<bool> _refreshAccessToken() async {
    if (_refreshToken == null || _refreshToken!.isEmpty) {
      return false;
    }

    try {
      final response = await _client.post(
        _uri('/admin/refresh'),
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'refreshToken': _refreshToken,
        }),
      );

      final data = _asMap(_decodeResponse(response));

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {
        return false;
      }

      final newIdToken = data['idToken']?.toString();
      final newRefreshToken =
          data['refreshToken']?.toString();

      if (newIdToken == null ||
          newIdToken.isEmpty ||
          newRefreshToken == null ||
          newRefreshToken.isEmpty) {
        return false;
      }

      await _saveTokens(
        newIdToken,
        newRefreshToken,
      );

      return true;
    } catch (_) {
      return false;
    }
  }

  // -----------------------------
  // درخواست عمومی HTTP
  // -----------------------------

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
    bool retryAfterRefresh = true,
  }) async {
    final request = http.Request(
      method,
      _uri(path),
    );

    request.headers['Content-Type'] = 'application/json';
    request.headers['Accept'] = 'application/json';

    if (authenticated) {
      if (_idToken == null || _idToken!.isEmpty) {
        throw FidelApiException('ابتدا وارد حساب مدیر شوید.');
      }

      request.headers['Authorization'] = 'Bearer $_idToken';
    }

    if (body != null) {
      request.body = jsonEncode(body);
    }

    http.Response response;

    try {
      final streamed = await _client.send(request);
      response = await http.Response.fromStream(streamed);
    } catch (e) {
      throw FidelApiException(
        'ارتباط با سرور برقرار نشد: $e',
      );
    }

    if (response.statusCode == 401 &&
        authenticated &&
        retryAfterRefresh) {
      final refreshed = await _refreshAccessToken();

      if (refreshed) {
        return _request(
          method,
          path,
          body: body,
          authenticated: authenticated,
          retryAfterRefresh: false,
        );
      }

      await logout();

      throw FidelApiException(
        'نشست شما منقضی شده است. دوباره وارد شوید.',
        statusCode: 401,
      );
    }

    final data = _decodeResponse(response);

    _checkResponse(response, data);

    return data;
  }

  // -----------------------------
  // ورود مدیر
  // -----------------------------

  Future<Map<String, dynamic>> login(
    String email,
    String password,
  ) async {
    final data = _asMap(
      await _request(
        'POST',
        '/admin/login',
        authenticated: false,
        body: {
          'email': email.trim(),
          'password': password,
        },
      ),
    );

    final idToken = data['idToken']?.toString();
    final refreshToken = data['refreshToken']?.toString();

    if (idToken == null ||
        idToken.isEmpty ||
        refreshToken == null ||
        refreshToken.isEmpty) {
      throw FidelApiException(
        'پاسخ ورود سرور معتبر نیست.',
      );
    }

    await _saveTokens(idToken, refreshToken);

    try {
      return await me();
    } catch (_) {
      await logout();
      rethrow;
    }
  }

  // -----------------------------
  // بررسی حساب مدیر
  // -----------------------------

  Future<Map<String, dynamic>> me() async {
    final result = await _request(
      'GET',
      '/admin/me',
    );

    return _asMap(result);
  }

  // -----------------------------
  // بازیابی رمز عبور
  // -----------------------------

  Future<void> passwordReset(String email) async {
    await _request(
      'POST',
      '/admin/password-reset',
      authenticated: false,
      body: {
        'email': email.trim(),
      },
    );
  }

  // -----------------------------
  // دریافت مجموعه اسناد
  // -----------------------------

  Future<List<Map<String, dynamic>>> getCollection(
    String collection,
  ) async {
    final result = await _request(
      'GET',
      '/data/${_segment(collection)}',
    );

    final data = _asMap(result);
    final documents = data['documents'];

    if (documents is! List) {
      return [];
    }

    return documents
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  // -----------------------------
  // دریافت یک سند
  // -----------------------------

  Future<Map<String, dynamic>> getDocument(
    String collection,
    String documentId,
  ) async {
    final result = await _request(
      'GET',
      '/data/${_segment(collection)}/${_segment(documentId)}',
    );

    return _asMap(result);
  }

  // -----------------------------
  // ایجاد سند جدید
  // -----------------------------

  Future<String> createDocument(
    String collection,
    Map<String, dynamic> data,
  ) async {
    final result = await _request(
      'POST',
      '/data/${_segment(collection)}',
      body: data,
    );

    final map = _asMap(result);
    final id = map['id']?.toString();

    if (id == null || id.isEmpty) {
      throw FidelApiException(
        'شناسه سند از سرور دریافت نشد.',
      );
    }

    return id;
  }

  // -----------------------------
  // جایگزینی کامل سند
  // -----------------------------

  Future<void> putDocument(
    String collection,
    String documentId,
    Map<String, dynamic> data,
  ) async {
    await _request(
      'PUT',
      '/data/${_segment(collection)}/${_segment(documentId)}',
      body: data,
    );
  }

  // -----------------------------
  // ویرایش بخشی از سند
  // -----------------------------

  Future<void> patchDocument(
    String collection,
    String documentId,
    Map<String, dynamic> data,
  ) async {
    await _request(
      'PATCH',
      '/data/${_segment(collection)}/${_segment(documentId)}',
      body: data,
    );
  }

  // -----------------------------
  // حذف سند
  // -----------------------------

  Future<void> deleteDocument(
    String collection,
    String documentId,
  ) async {
    await _request(
      'DELETE',
      '/data/${_segment(collection)}/${_segment(documentId)}',
    );
  }

  // -----------------------------
  // دریافت تصاویر یک محصول
  // -----------------------------

  Future<List<Map<String, dynamic>>> getProductImages(
    String productId,
  ) async {
    final result = await _request(
      'GET',
      '/data/product_images/${_segment(productId)}/images',
    );

    final data = _asMap(result);
    final documents = data['documents'];

    if (documents is! List) {
      return [];
    }

    return documents
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  // -----------------------------
  // ذخیره تصویر محصول
  // -----------------------------

  Future<void> putProductImage(
    String productId,
    String imageId,
    Map<String, dynamic> data,
  ) async {
    await _request(
      'PUT',
      '/data/product_images/${_segment(productId)}/images/${_segment(imageId)}',
      body: data,
    );
  }

  // -----------------------------
  // حذف تصویر محصول
  // -----------------------------

  Future<void> deleteProductImage(
    String productId,
    String imageId,
  ) async {
    await _request(
      'DELETE',
      '/data/product_images/${_segment(productId)}/images/${_segment(imageId)}',
    );
  }

  // -----------------------------
  // عملیات گروهی
  // -----------------------------

  Future<void> batch(
    List<Map<String, dynamic>> operations,
  ) async {
    await _request(
      'POST',
      '/batch',
      body: {
        'operations': operations,
      },
    );
  }

  // -----------------------------
  // مقادیر ویژه فایراستور
  // -----------------------------

  static Map<String, dynamic> serverTimestamp() {
    return {
      '__fidelFieldValue': 'serverTimestamp',
    };
  }

  static Map<String, dynamic> deleteField() {
    return {
      '__fidelFieldValue': 'delete',
    };
  }
}
