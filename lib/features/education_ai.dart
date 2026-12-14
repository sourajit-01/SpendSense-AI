import 'dart:convert';

import 'package:http/http.dart' as http;

enum SpendEducationTopic {
  spending,
  budgeting,
  saving;

  static SpendEducationTopic classifyLocally(String question) {
    final q = question.toLowerCase();
    if (q.contains('sav') || q.contains('goal')) return saving;
    if (q.contains('spend') || q.contains('compar')) return spending;
    return budgeting;
  }
}

class SpendEducationAiException implements Exception {
  const SpendEducationAiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

abstract final class SpendEducationAI {
  static const origin = String.fromEnvironment(
    'SPEND_AI_ORIGIN',
    defaultValue: 'https://gfsttmsfduhlmzxnsqka.supabase.co',
  );

  static Uri endpoint(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasPort && uri.port != 443) ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const SpendEducationAiException(
        'Online AI is not configured for this build.',
      );
    }
    return uri.replace(path: '/functions/v1/spendsense-ai');
  }

  // The request can carry only an enum value. Typed questions, financial
  // amounts, receipts, records and category labels are never accepted here.
  static Future<String> request(
    SpendEducationTopic topic, {
    required String firebaseIdToken,
    String serviceOrigin = origin,
    http.Client? httpClient,
  }) async {
    final destination = endpoint(serviceOrigin);
    if (firebaseIdToken.isEmpty) {
      throw const SpendEducationAiException('Sign in again to use AI.');
    }
    final client = httpClient ?? http.Client();
    try {
      final req = http.Request('POST', destination)
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $firebaseIdToken',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        })
        ..body = jsonEncode({'app': 'spendsense', 'topic': topic.name});
      final response = await (() async {
        final streamed = await client.send(req);
        return http.Response.fromStream(streamed);
      })().timeout(const Duration(seconds: 35));
      final status = response.statusCode;
      if (status != 200) {
        throw SpendEducationAiException(switch (status) {
          401 => 'Sign in again to use AI.',
          403 => 'This account cannot use SpendSense AI.',
          429 => 'The AI quota is temporarily full. Try again later.',
          _ => 'Could not reach SpendSense AI. Try again later.',
        }, statusCode: status);
      }
      try {
        final result = jsonDecode(utf8.decode(response.bodyBytes));
        if (result is Map && result['answer'] is String) {
          final answer = (result['answer'] as String).trim();
          if (answer.isNotEmpty) return answer;
        }
      } on FormatException {
        // The response body is deliberately not displayed or logged.
      }
      throw const SpendEducationAiException(
        'No answer was returned. Try again.',
      );
    } finally {
      if (httpClient == null) client.close();
    }
  }
}
