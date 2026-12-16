import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/weekly_plan.dart';

/// "Bu hafta ne giysem" planlayıcısı uç noktaları.
class PlannerRepository {
  final _api = ApiClient.instance;

  Future<WeekState> getWeek(DateTime start) async {
    final res = await _api.get('/planner/week?start=${isoDate(start)}');
    return WeekState.fromJson(res as Map<String, dynamic>);
  }

  Future<WeeklyPlan> plan(
    DateTime start,
    List<PlanDayInput> days, {
    double? latitude,
    double? longitude,
    List<Map<String, dynamic>>? locked,
  }) async {
    final res = await _api.post(
      '/planner/week',
      body: {
        'start': isoDate(start),
        'lat': ?latitude,
        'lon': ?longitude,
        'days': days.map((d) => d.toJson()).toList(),
        'locked': ?locked,
      },
    );
    return WeeklyPlan.fromJson(res as Map<String, dynamic>);
  }

  Future<void> reserve(WeeklyPlan plan) async {
    await _api.post('/planner/week/reserve', body: plan.reserveJson());
  }

  Future<void> cancel(DateTime start) async {
    await _api.delete('/planner/week?start=${isoDate(start)}');
  }

  Future<PlannedDays> planned() async {
    final res = await _api.get('/planner/planned');
    return PlannedDays.fromJson(res as Map<String, dynamic>);
  }
}
