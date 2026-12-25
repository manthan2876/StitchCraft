/* lib/core/services/database/measurement_db_extension.dart */
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;
import '../../models/measurement_model.dart';
import '../auth_service.dart';
import '../database_service.dart';

extension MeasurementDbExtension on DatabaseService {
  Future<String> addMeasurement(Measurement measurement) async {
    final id = measurement.id.isEmpty ? uuid.v4() : measurement.id;
    final updatedMeasurement = measurement.copyWith(
      id: id,
      syncStatus: 1,
      updatedAt: DateTime.now(),
    );

    final map = updatedMeasurement.toMap()..['id'] = id;
    await localDb.insertMeasurement(map);
    DatabaseService.measurementSignal.add(null);

    // Opportunistic offline-first push to /v1/customers/:id/measurements
    try {
      final token = await AuthService().getToken();
      if (token != null && token.isNotEmpty && measurement.customerId.isNotEmpty) {
        final response = await http
            .post(
              Uri.parse(
                '${AuthService.baseUrl}/customers/${measurement.customerId}/measurements',
              ),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: json.encode({
                'garmentType': measurement.garmentType,
                'values': map['values'] is Map
                    ? map['values']
                    : <String, dynamic>{
                        if (map['measurements'] is Map) ...(map['measurements'] as Map),
                      },
                'takenOn': DateTime.now().toIso8601String().split('T').first,
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200 || response.statusCode == 201) {
          await localDb.updateSyncStatus('measurements', id, 0);
        }
      }
    } catch (e) {
      developer.log(
        'Measurement create queued locally for sync: $e',
        name: 'MeasurementDbExtension',
      );
    }

    return id;
  }

  Stream<List<Measurement>> getMeasurements() async* {
    yield await getMeasurementsList();
    yield* DatabaseService.measurementSignal.stream.asyncMap((_) => getMeasurementsList());
  }

  Future<List<Measurement>> getMeasurementsList() async {
    final maps = await localDb.getUnsyncedRecords('measurements');
    return maps.map((m) => Measurement.fromMap(m, m['id'] as String)).toList();
  }

  Stream<List<Measurement>> getMeasurementsByCustomerId(String customerId) async* {
    yield await getMeasurementsListByCustomer(customerId);
    yield* DatabaseService.measurementSignal.stream.asyncMap((_) => getMeasurementsListByCustomer(customerId));
  }

  Future<void> updateMeasurement(Measurement measurement) async {
    final updatedMeasurement = measurement.copyWith(
      syncStatus: 1,
      updatedAt: DateTime.now(),
    );
    await localDb.insertMeasurement(updatedMeasurement.toMap()..['id'] = measurement.id);
    DatabaseService.measurementSignal.add(null);
  }

  Future<void> deleteMeasurement(String id) async {
    await localDb.updateSyncStatus('measurements', id, 2);
    DatabaseService.measurementSignal.add(null);

    try {
      final token = await AuthService().getToken();
      if (token != null && token.isNotEmpty) {
        final response = await http
            .delete(
              Uri.parse('${AuthService.baseUrl}/measurements/$id'),
              headers: {
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200 || response.statusCode == 204) {
          await localDb.updateSyncStatus('measurements', id, 0);
        }
      }
    } catch (e) {
      developer.log(
        'Measurement delete queued locally for sync: $e',
        name: 'MeasurementDbExtension',
      );
    }
  }

  Future<List<Measurement>> getMeasurementsListByCustomer(String customerId) async {
    final maps = await localDb.getMeasurementsByCustomer(customerId);
    return maps.map((m) => Measurement.fromMap(m, m['id'] as String)).toList();
  }
}
