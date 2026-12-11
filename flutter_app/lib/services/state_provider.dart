/// Reactive state for the oculus-lite paper dashboard.
///
/// Trimmed from the original companion state provider: no user, no auth, no
/// websocket, no kill switch and no tournament data. All slices come from the
/// read-only paper API served by the lite engine.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/dashboard_status.dart';
import 'api_client.dart';
import 'equity_data_provider.dart';

class OculusState extends ChangeNotifier {
  OculusState({required this.apiClient});

  final ApiClient apiClient;

  DashboardStatus? status;
  Map<String, double> equityCurve = const <String, double>{};
  List<Map<String, dynamic>> trades = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> positions = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> fills = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> parameters = <Map<String, dynamic>>[];
  bool isLoading = false;
  bool isConnected = false;
  String? error;

  bool _disposed = false;
  Timer? _notifyBatchTimer;
  static const Duration _notifyBatchWindow = Duration(milliseconds: 100);

  void _notify() {
    if (_disposed) return;
    _notifyBatchTimer ??= Timer(_notifyBatchWindow, () {
      _notifyBatchTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> refresh() async {
    isLoading = true;
    error = null;
    _notify();
    try {
      status = DashboardStatus.fromJson(await apiClient.getStatus());
      equityCurve = JsonEquityCurve(await apiClient.getEquityCurve()).getEquityCurve();
      trades = _rows(await apiClient.getTrades(), 'trades');
      positions = _rows(await apiClient.getPositions(), 'positions');
      fills = _rows(await apiClient.getFills(), 'fills');
      parameters = _rows(await apiClient.getParameters(), 'parameters');
      isConnected = true;
    } catch (e) {
      error = e.toString();
      isConnected = false;
    } finally {
      isLoading = false;
      _notify();
    }
  }

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> body, String key) {
    final raw = body[key];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyBatchTimer?.cancel();
    super.dispose();
  }
}
