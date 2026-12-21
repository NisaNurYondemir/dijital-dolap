import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dijital_dolap/data/api_client.dart';

/// Sahte sunucu: erişim anahtarı "A1" bir kez geçerli, sonra süresi doluyor.
class FakeServer {
  String validAccess = 'A1';
  String validRefresh = 'R1';
  int refreshCalls = 0;
  bool refreshFails = false;
  bool offline = false;
  final calls = <String>[];

  MockClient get client => MockClient((req) async {
        if (offline) throw http.ClientException('ağ yok');
        calls.add(req.url.path);
        if (req.url.path == '/auth/refresh') {
          refreshCalls++;
          final body = jsonDecode(req.body) as Map;
          if (refreshFails || body['refresh_token'] != validRefresh) {
            return http.Response(jsonEncode({'detail': 'bitti'}), 401);
          }
          validAccess = 'A${refreshCalls + 1}';
          validRefresh = 'R${refreshCalls + 1}';
          return http.Response(
            jsonEncode({
              'access_token': validAccess,
              'refresh_token': validRefresh,
              'token_type': 'bearer',
              'expires_in': 3600,
            }),
            200,
          );
        }
        if (req.headers['Authorization'] != 'Bearer $validAccess') {
          return http.Response(jsonEncode({'detail': 'Geçersiz token'}), 401);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      });
}

void main() {
  late FakeServer server;
  late ApiClient api;
  late int unauthorized;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = FakeServer();
    api = ApiClient.instance;
    api.httpClient = server.client;
    unauthorized = 0;
    api.onUnauthorized = () => unauthorized++;
    await api.clearToken();
    await api.saveSession({
      'access_token': 'A1',
      'refresh_token': 'R1',
      'expires_in': 3600,
    });
  });

  test('süresi dolan anahtar sessizce yenilenir ve istek tekrarlanır',
      () async {
    server.validAccess = 'X'; // A1'in süresi doldu
    server.validRefresh = 'R1';
    final res = await api.get('/clothing/');
    expect(res, {'ok': true});
    expect(server.refreshCalls, 1);
    expect(unauthorized, 0);
    expect(api.refreshToken, 'R2');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('refresh_token'), 'R2');
  });

  test('aynı anda gelen 401lerde tek yenileme yapılır', () async {
    server.validAccess = 'X';
    final results = await Future.wait([
      api.get('/a'),
      api.get('/b'),
      api.get('/c'),
    ]);
    expect(results, everyElement({'ok': true}));
    expect(server.refreshCalls, 1);
  });

  test('yenileme anahtarı da geçersizse oturum kapanır', () async {
    server.validAccess = 'X';
    server.refreshFails = true;
    await expectLater(
      api.get('/clothing/'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'code', 401)),
    );
    expect(unauthorized, 1);
    expect(api.hasToken, isFalse);
  });

  test('sunucuya ulaşılamazsa oturum kapatılmaz', () async {
    server.offline = true;
    await expectLater(
      api.get('/clothing/'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'code', 0)),
    );
    expect(unauthorized, 0);
    expect(api.hasToken, isTrue);
  });

  test('süresi bitmek üzereyse istekten önce yenilenir', () async {
    await api.saveSession({
      'access_token': 'A1',
      'refresh_token': 'R1',
      'expires_in': 30, // 1 dakikadan az kaldı
    });
    final res = await api.get('/clothing/');
    expect(res, {'ok': true});
    expect(server.calls, ['/auth/refresh', '/clothing/']);
  });

  test('eski sürümden kalan (yenileme anahtarsız) oturum girişe döner',
      () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'ESKI'});
    await api.loadToken();
    expect(api.hasToken, isTrue);
    await expectLater(api.get('/clothing/'), throwsA(isA<ApiException>()));
    expect(unauthorized, 1);
    expect(server.refreshCalls, 0);
  });
}
