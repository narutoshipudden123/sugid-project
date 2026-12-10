import 'dart:async';
import '../models/advisory_model.dart';

class AdvisoryService {
  final List<AdvisoryModel> _advisories = [];
  final _advisoryController = StreamController<List<AdvisoryModel>>.broadcast();

  AdvisoryService() {
    _seedAdvisories();
  }

  Stream<List<AdvisoryModel>> get advisoryStream => _advisoryController.stream;
  List<AdvisoryModel> get allAdvisories => List.unmodifiable(_advisories);

  void _seedAdvisories() {
    final now = DateTime.now();

    _advisories.addAll([
      AdvisoryModel(
        id: 'ADV-2026-01',
        title: 'Typhoon Gale & Storm Surge Warning — Coastal Iloilo City',
        content: 'PAGASA weather bulletin indicates moderate to heavy rainfall with coastal wave surges up to 2.5 meters. Small sea vessels are advised not to venture out. Fisherfolk in Arevalo and Lapuz must secure gear.',
        severity: 'Warning',
        targetBarangays: [
          'Arevalo - Villa Beach',
          'Lapuz - Bo. Obrero',
          'Molo - Calumpang',
        ],
        authorName: 'Director Elena Gomez (CDRRMO)',
        publishedAt: now.subtract(const Duration(hours: 3)),
        expiresAt: now.add(const Duration(hours: 21)),
        isActive: true,
      ),
      AdvisoryModel(
        id: 'ADV-2026-02',
        title: 'Jaro River High Water Level Watch',
        content: 'Heavy upstream rainfall in Maasin and Alimodian has caused the Jaro River tributary water level to approach alert stage. Residents in low-lying riverside areas are advised to monitor barangay sound sirens.',
        severity: 'Watch',
        targetBarangays: [
          'Jaro - Quintin Salas',
          'Jaro - Sambag',
          'Jaro - Dungon B',
        ],
        authorName: 'CDRRMO Hydrology Division',
        publishedAt: now.subtract(const Duration(hours: 6)),
        isActive: true,
      ),
    ]);

    _advisoryController.add(_advisories);
  }

  Future<AdvisoryModel> broadcastAdvisory({
    required String title,
    required String content,
    required String severity,
    required List<String> targetBarangays,
    required String authorName,
  }) async {
    await Future.delayed(const Duration(milliseconds: 400));
    final newAdvisory = AdvisoryModel(
      id: 'ADV-${DateTime.now().year}-0${_advisories.length + 1}',
      title: title,
      content: content,
      severity: severity,
      targetBarangays: targetBarangays,
      authorName: authorName,
      publishedAt: DateTime.now(),
      isActive: true,
    );

    _advisories.insert(0, newAdvisory);
    _advisoryController.add(_advisories);
    return newAdvisory;
  }
}
