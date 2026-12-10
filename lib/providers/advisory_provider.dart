import 'package:flutter/material.dart';
import '../models/advisory_model.dart';
import '../services/advisory_service.dart';

class AdvisoryProvider extends ChangeNotifier {
  final AdvisoryService _advisoryService;
  List<AdvisoryModel> _advisories = [];
  bool _isBroadcasting = false;

  AdvisoryProvider(this._advisoryService) {
    _advisories = _advisoryService.allAdvisories;
    _advisoryService.advisoryStream.listen((updated) {
      _advisories = updated;
      notifyListeners();
    });
  }

  List<AdvisoryModel> get allAdvisories => _advisories;
  List<AdvisoryModel> get activeAdvisories =>
      _advisories.where((e) => e.isActive).toList();
  bool get isBroadcasting => _isBroadcasting;

  Future<bool> broadcastAdvisory({
    required String title,
    required String content,
    required String severity,
    required List<String> targetBarangays,
    required String authorName,
  }) async {
    _isBroadcasting = true;
    notifyListeners();

    try {
      await _advisoryService.broadcastAdvisory(
        title: title,
        content: content,
        severity: severity,
        targetBarangays: targetBarangays,
        authorName: authorName,
      );
      _isBroadcasting = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isBroadcasting = false;
      notifyListeners();
      return false;
    }
  }
}
