import 'package:pwa/constants/api.dart';
import 'package:pwa/services/http.service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpService api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = HttpService();
    api.dio.interceptors.clear();
  });
  tearDown(() => api.dio.close(force: true));
  testWidgets(
      'a stalled adapter cannot hang a booking read or replay it after deadline',
      (t) async {
    var calls = 0;
    late RequestOptions request;
    late RequestInterceptorHandler handler;
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      request = r;
      handler = h;
      calls++;
    }));
    final future = api.get(Api.bookingCurrent, includeHeaders: false);
    await t.pump();
    await t.pump(const Duration(seconds: 15));
    final response = await future;
    expect(response.statusCode, 408);
    expect(response.extra['bookingFailure'], 'deadline');
    expect(request.cancelToken!.isCancelled, isTrue);
    handler.resolve(Response(
        requestOptions: request, statusCode: 200, data: {'order': null}));
    await t.pump(const Duration(seconds: 1));
    expect(calls, 1);
    expect(response.statusCode, 408);
  });
  testWidgets('actual HTTP 400 remains a server response', (t) async {
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      h.resolve(Response(
          requestOptions: r, statusCode: 400, data: {'message': 'error'}));
    }));
    final future = api.get(Api.bookingCurrent, includeHeaders: false);
    await t.pump(const Duration(milliseconds: 100));
    final response = await future;
    expect(response.statusCode, 400);
    expect(response.extra['bookingFailure'], isNull);
  });
  testWidgets('independent cancellation is not a server response or deadline',
      (t) async {
    api.dio.interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      h.reject(DioException(requestOptions: r, type: DioExceptionType.cancel));
    }));
    final future = api.get(Api.bookingCurrent, includeHeaders: false);
    await t.pump(const Duration(milliseconds: 100));
    final response = await future;
    expect(response.statusCode, 0);
    expect(response.extra['bookingFailure'], 'cancel');
  });
}
