import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripmate/services/geocoding_service.dart';
import 'package:tripmate/services/service_exception.dart';

void main() {
  test('finds a place, identifies the app and caches the answer', () async {
    final requests = <http.Request>[];
    final service = NominatimGeocodingService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          '[{"lat":"41.8933","lon":"12.4829","name":"Roma"}]',
          200,
        );
      }),
    );

    final point = await service.locate(' Rome, Italy ');
    expect(point, (latitude: 41.8933, longitude: 12.4829));
    expect(await service.locate('rome, italy'), point);
    expect(requests, hasLength(1));
    expect(requests.single.url.host, 'nominatim.openstreetmap.org');
    expect(requests.single.url.queryParameters['q'], 'rome, italy');
    expect(requests.single.headers['User-Agent'], startsWith('TripMate/'));
  });

  test('no match is null and an empty query sends nothing', () async {
    var calls = 0;
    final service = NominatimGeocodingService(
      client: MockClient((_) async {
        calls++;
        return http.Response('[]', 200);
      }),
    );
    expect(await service.locate('Nowhere Town 123'), isNull);
    expect(await service.locate('   '), isNull);
    expect(calls, 1);
  });

  test('a network failure becomes a readable error', () async {
    final service = NominatimGeocodingService(
      client: MockClient((_) async => http.Response('busy', 503)),
    );
    await expectLater(
      service.locate('Rome'),
      throwsA(isA<DataServiceException>()),
    );
  });
}
