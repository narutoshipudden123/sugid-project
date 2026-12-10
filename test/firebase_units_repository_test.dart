import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/services/firebase_units_repository.dart';

class _FakeAuthUser extends Fake implements User {
  _FakeAuthUser(this._uid);

  final String _uid;

  @override
  String get uid => _uid;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  _FakeFirebaseAuth(this.currentUser);

  @override
  User? currentUser;
}

class _FakeCallLogStore {
  int _counter = 0;
  final Map<String, Map<String, dynamic>> docs = <String, Map<String, dynamic>>{};
  String? lastDocId;
  Map<String, dynamic>? lastPayload;

  String nextId() => 'log-auto-${++_counter}';
}

// ignore: subtype_of_sealed_class
class _FakeDocumentReference extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocumentReference(this._store, this.id);

  final _FakeCallLogStore _store;

  @override
  final String id;

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final copy = Map<String, dynamic>.from(data);
    _store.docs[id] = copy;
    _store.lastDocId = id;
    _store.lastPayload = copy;
  }
}

// ignore: subtype_of_sealed_class
class _FakeCollectionReference extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionReference(this._store);

  final _FakeCallLogStore _store;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? _store.nextId();
    return _FakeDocumentReference(_store, id);
  }
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  _FakeFirestore(this._store);

  final _FakeCallLogStore _store;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionReference(_store);
  }
}

void main() {
  group('FirebaseUnitsRepository.addCallLog (DISP-03)', () {
    late _FakeCallLogStore store;
    late _FakeFirebaseAuth auth;
    late FirebaseUnitsRepository repository;

    setUp(() {
      store = _FakeCallLogStore();
      auth = _FakeFirebaseAuth(_FakeAuthUser('disp-uid-authenticated'));
      repository = FirebaseUnitsRepository(
        firestore: _FakeFirestore(store),
        auth: auth,
      );
    });

    test('rejects unauthenticated call-log writes with zero Firestore writes', () async {
      auth.currentUser = null;

      await expectLater(
        repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'Kitchen fire reported along Calle Real.',
          dispatcherName: 'Dispatcher One',
        ),
        throwsA(isA<StateError>()),
      );
      expect(store.docs, isEmpty);
    });

    test('rejects empty and whitespace-only required fields without writing', () async {
      final invalidCalls = <Future<void> Function()>[
        () => repository.addCallLog(
          callerName: '   ',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
        ),
        () => repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '',
          category: 'Fire',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
        ),
        () => repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: '  ',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
        ),
        () => repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: '\t',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
        ),
        () => repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: '   ',
          dispatcherName: 'Dispatcher One',
        ),
        () => repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: '',
        ),
      ];

      for (final call in invalidCalls) {
        await expectLater(call(), throwsA(isA<ArgumentError>()));
      }
      expect(store.docs, isEmpty);
    });

    test('rejects oversized field values without writing', () async {
      await expectLater(
        repository.addCallLog(
          callerName: 'A' * 121,
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'D' * 1001,
          dispatcherName: 'Dispatcher One',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repository.addCallLog(
          callerName: 'Maria Santos',
          callerPhone: '+639171234567',
          category: 'Fire',
          priority: 'High',
          description: 'Valid description',
          dispatcherName: 'Dispatcher One',
          incidentId: 'I' * 121,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(store.docs, isEmpty);
    });

    test(
      'trims values, derives dispatcherId from authenticated Firebase user, normalizes blank incidentId to null, and preserves exact 10-field schema',
      () async {
        await repository.addCallLog(
          callerName: '  Elena Reyes  ',
          callerPhone: '  +639178889999  ',
          category: '  Flood  ',
          priority: '  High  ',
          description: '  Water rising near Jaro bridge.  ',
          dispatcherName: '  Dispatcher Ana Cruz  ',
          incidentId: '   ',
        );

        expect(store.docs, hasLength(1));
        final payload = store.lastPayload!;
        expect(
          payload.keys.toSet(),
          equals(<String>{
            'id',
            'callerName',
            'callerPhone',
            'category',
            'priority',
            'description',
            'dispatcherId',
            'dispatcherName',
            'createdAt',
            'incidentId',
          }),
        );
        expect(payload['id'], store.lastDocId);
        expect(payload['callerName'], 'Elena Reyes');
        expect(payload['callerPhone'], '+639178889999');
        expect(payload['category'], 'Flood');
        expect(payload['priority'], 'High');
        expect(payload['description'], 'Water rising near Jaro bridge.');
        expect(payload['dispatcherId'], 'disp-uid-authenticated');
        expect(payload['dispatcherName'], 'Dispatcher Ana Cruz');
        expect(payload['createdAt'], isA<FieldValue>());
        expect(payload['incidentId'], isNull);
      },
    );

    test('preserves trimmed non-empty optional incidentId when provided', () async {
      await repository.addCallLog(
        callerName: 'Elena Reyes',
        callerPhone: '+639178889999',
        category: 'Fire',
        priority: 'Urgent',
        description: 'Smoke reported near Molo Plaza.',
        dispatcherName: 'Dispatcher Ana Cruz',
        incidentId: '  INC-REAL-2026-01  ',
      );

      expect(store.lastPayload?['incidentId'], 'INC-REAL-2026-01');
      expect(store.lastPayload?['dispatcherId'], 'disp-uid-authenticated');
    });
  });
}
