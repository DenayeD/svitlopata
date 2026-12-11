import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/features/places/data/queue_search_api.dart';

void main() {
  test('requests the subqueue using the city, street, and house ids', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/api/v1/queue/search');
          expect(options.queryParameters, {
            'cityId': '26499',
            'streetId': '280915',
            'houseId': '1',
          });
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'step': 'subqueue',
                'results': [
                  {
                    'id': '2.2',
                    'label': 'Підчерга 2.2',
                    'subqueues': ['2.2'],
                  },
                ],
              },
            ),
          );
        },
      ),
    );

    final response = await QueueSearchApi(dio)
        .search({'cityId': '26499', 'streetId': '280915', 'houseId': '1'});

    expect(response.step, 'subqueue');
    expect(response.results.single.subqueues, ['2.2']);
  });
}
