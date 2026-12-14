import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spendsense/features/education_ai.dart';

void main() {
  const origin = 'https://example.supabase.co';

  test(
    'local text selects a topic and only identifiers go over the wire',
    () async {
      const privateQuestion = 'compare spending 18242 at PrivateShop';
      final topic = SpendEducationTopic.classifyLocally(privateQuestion);
      expect(topic, SpendEducationTopic.spending);
      final transport = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.toString(), '$origin/functions/v1/spendsense-ai');
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer test-firebase-token');
        expect(jsonDecode(request.body), {
          'app': 'spendsense',
          'topic': 'spending',
        });
        expect(request.body, isNot(contains('18242')));
        expect(request.body, isNot(contains('PrivateShop')));
        return http.Response('{"answer": "General guidance only."}', 200);
      });
      addTearDown(transport.close);
      expect(
        await SpendEducationAI.request(
          topic,
          firebaseIdToken: 'test-firebase-token',
          serviceOrigin: origin,
          httpClient: transport,
        ),
        'General guidance only.',
      );
    },
  );

  test('unconfigured or unsafe origins cannot receive ID tokens', () {
    for (final value in [
      '',
      'http://example.supabase.co',
      'https://account@example.supabase.co',
      '$origin/unexpected',
      '$origin?key=private',
    ]) {
      expect(
        () => SpendEducationAI.endpoint(value),
        throwsA(isA<SpendEducationAiException>()),
      );
    }
  });

  test('quota error is normalized and upstream body stays private', () async {
    final transport = MockClient(
      (_) async => http.Response('private debug detail', 429),
    );
    addTearDown(transport.close);
    await expectLater(
      SpendEducationAI.request(
        SpendEducationTopic.saving,
        firebaseIdToken: 'test-firebase-token',
        serviceOrigin: origin,
        httpClient: transport,
      ),
      throwsA(
        isA<SpendEducationAiException>().having(
          (e) => e.message,
          'message',
          'The AI quota is temporarily full. Try again later.',
        ),
      ),
    );
  });
}
