import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/declutter.dart';

/// Elden çıkarma (bağış/satış) önerileri.
class InsightsRepository {
  final _api = ApiClient.instance;

  Future<DeclutterData> declutter() async {
    final res = await _api.get('/insights/declutter');
    return DeclutterData.fromJson(res as Map<String, dynamic>);
  }

  /// action: bagis | satis | geri_donusum | tut
  Future<RemovalSummary?> act(int itemId, String action) async {
    final res = await _api.post('/insights/declutter/$itemId',
        body: {'action': action}) as Map<String, dynamic>;
    final removed = res['removed'];
    return removed is Map<String, dynamic>
        ? RemovalSummary.fromJson(removed)
        : null;
  }
}
