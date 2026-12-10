import 'package:flutter/foundation.dart';

class _RateLimitEntry {
  const _RateLimitEntry({
    required this.failedCount,
    required this.lastAttemptAt,
    this.blockedUntil,
  });

  final int failedCount;
  final DateTime lastAttemptAt;
  final DateTime? blockedUntil;
}

class StaffLoginRateLimiter {
  StaffLoginRateLimiter({
    DateTime Function()? clock,
    this.maxFailedAttempts = defaultMaxFailedAttempts,
    this.initialCooldownSeconds = defaultInitialCooldownSeconds,
    this.maxCooldownSeconds = defaultMaxCooldownSeconds,
    this.staleEntryTtl = defaultStaleEntryTtl,
    this.maxTrackedIdentifiers = defaultMaxTrackedIdentifiers,
  }) : _clock = clock ?? DateTime.now;

  static const int defaultMaxFailedAttempts = 5;
  static const int defaultInitialCooldownSeconds = 30;
  static const int defaultMaxCooldownSeconds = 300;
  static const Duration defaultStaleEntryTtl = Duration(minutes: 30);
  static const int defaultMaxTrackedIdentifiers = 100;

  final DateTime Function() _clock;
  final int maxFailedAttempts;
  final int initialCooldownSeconds;
  final int maxCooldownSeconds;
  final Duration staleEntryTtl;
  final int maxTrackedIdentifiers;

  final Map<String, _RateLimitEntry> _entries = <String, _RateLimitEntry>{};

  static String normalizeIdentifier(String rawIdentifier) =>
      rawIdentifier.trim().toLowerCase();

  @visibleForTesting
  int get trackedIdentifierCount => _entries.length;

  int remainingCooldownSeconds(String rawIdentifier) {
    final now = _clock();
    _pruneStale(now);
    final key = normalizeIdentifier(rawIdentifier);
    if (key.isEmpty) return 0;

    final entry = _entries[key];
    if (entry == null || entry.blockedUntil == null) return 0;
    if (!now.isBefore(entry.blockedUntil!)) return 0;

    final remainingMs = entry.blockedUntil!.difference(now).inMilliseconds;
    final seconds = (remainingMs / 1000).ceil();
    return seconds.clamp(1, maxCooldownSeconds);
  }

  int recordFailure(String rawIdentifier) {
    final now = _clock();
    _pruneStale(now);
    final key = normalizeIdentifier(rawIdentifier);
    if (key.isEmpty) return 0;

    final existing = _entries[key];
    if (existing == null) {
      _evictOldestIfAtCapacity();
    }

    final nextCount = (existing?.failedCount ?? 0) + 1;
    int cooldownSeconds = 0;
    DateTime? blockedUntil;

    if (nextCount >= maxFailedAttempts) {
      final exponent = (nextCount - maxFailedAttempts).clamp(0, 10);
      final computed = initialCooldownSeconds * (1 << exponent);
      cooldownSeconds = computed > maxCooldownSeconds
          ? maxCooldownSeconds
          : computed;
      blockedUntil = now.add(Duration(seconds: cooldownSeconds));
    }

    _entries[key] = _RateLimitEntry(
      failedCount: nextCount,
      lastAttemptAt: now,
      blockedUntil: blockedUntil,
    );
    return cooldownSeconds;
  }

  void recordSuccess(String rawIdentifier) {
    final key = normalizeIdentifier(rawIdentifier);
    if (key.isEmpty) return;
    _entries.remove(key);
  }

  void _pruneStale(DateTime now) {
    _entries.removeWhere((_, entry) {
      final cooldownActive =
          entry.blockedUntil != null && now.isBefore(entry.blockedUntil!);
      if (cooldownActive) return false;
      return now.difference(entry.lastAttemptAt) >= staleEntryTtl;
    });
  }

  void _evictOldestIfAtCapacity() {
    while (_entries.length >= maxTrackedIdentifiers && _entries.isNotEmpty) {
      String? oldestKey;
      DateTime? oldestTime;
      for (final entry in _entries.entries) {
        if (oldestTime == null ||
            entry.value.lastAttemptAt.isBefore(oldestTime)) {
          oldestTime = entry.value.lastAttemptAt;
          oldestKey = entry.key;
        }
      }
      if (oldestKey == null) break;
      _entries.remove(oldestKey);
    }
  }
}
