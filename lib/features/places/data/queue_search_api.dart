import 'dart:async';

import 'package:dio/dio.dart';

class QueueSearchResult {
  const QueueSearchResult({
    required this.id,
    required this.label,
    required this.subqueues,
  });

  factory QueueSearchResult.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    final subqueuesJson = json['subqueues'];
    if (id is! String && id is! num) {
      throw const FormatException('Invalid queue search result id');
    }
    if (label is! String) {
      throw const FormatException('Invalid queue search result label');
    }
    if (subqueuesJson != null && subqueuesJson is! List) {
      throw const FormatException('Invalid queue search subqueues');
    }
    final subqueues = subqueuesJson == null
        ? const <String>[]
        : subqueuesJson
              .map<String>((item) {
                if (item is! String) {
                  throw const FormatException('Invalid subqueue value');
                }
                return item;
              })
              .toList(growable: false);

    return QueueSearchResult(
      id: id.toString(),
      label: label,
      subqueues: subqueues,
    );
  }

  final String id;
  final String label;
  final List<String> subqueues;
}

class QueueSearchResponse {
  const QueueSearchResponse({required this.step, required this.results});

  factory QueueSearchResponse.fromJson(Map<String, dynamic> json) {
    final step = json['step'];
    final resultsJson = json['results'];
    if (step is! String || resultsJson is! List) {
      throw const FormatException('Invalid queue search response');
    }
    return QueueSearchResponse(
      step: step,
      results: resultsJson
          .map((item) {
            if (item is! Map<String, dynamic>) {
              throw const FormatException('Invalid queue search result');
            }
            return QueueSearchResult.fromJson(item);
          })
          .toList(growable: false),
    );
  }

  final String step;
  final List<QueueSearchResult> results;
}

class QueueSearchApi {
  const QueueSearchApi(this._dio);

  final Dio _dio;

  Future<QueueSearchResponse> search(
    Map<String, String> parameters, {
    CancelToken? cancelToken,
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final response = await _dio.get<Object?>(
          '/api/v1/queue/search',
          queryParameters: parameters,
          cancelToken: cancelToken,
        );
        return _parse(response.data);
      } on DioException catch (error) {
        if (cancelToken?.isCancelled == true) {
          rethrow;
        }
        final status = error.response?.statusCode;
        final temporary = status == null ||
            status == 502 ||
            status == 503 ||
            status == 504 ||
            error.type == DioExceptionType.connectionTimeout ||
            error.type == DioExceptionType.receiveTimeout ||
            error.type == DioExceptionType.connectionError;
        if (!temporary || attempt == 2) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
      }
    }
    throw StateError('Queue search retry loop exited unexpectedly');
  }

  QueueSearchResponse _parse(Object? data) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Expected a queue search JSON object');
    }
    return QueueSearchResponse.fromJson(data);
  }
}
