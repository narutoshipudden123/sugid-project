const { assert } = require('chai');
const firebase = require('firebase/compat/app').default;
require('firebase/compat/firestore');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const PROJECT_ID = `demo-sugid-firestore-${process.pid}-${Date.now()}`;

async function createAuthContext(env, uid, claims = {}) {
  return env.authenticatedContext(uid, claims);
}

function createUnauthContext(env) {
  return env.unauthenticatedContext();
}

function buildIncident(overrides = {}) {
  const now = new Date();
  return {
    id: overrides.id || 'INC-TEST-001',
    reporterId: overrides.reporterId || 'citizen-123',
    reporterName: overrides.reporterName || 'Test Citizen',
    reporterPhone: overrides.reporterPhone || '+639171234567',
    category: overrides.category || 'Fire',
    description: overrides.description || 'A test incident description that is long enough.',
    photoUrl: overrides.photoUrl || 'https://storage.example.com/incident_photos/INC-TEST-001/citizen-123_1234567890.jpg',
    latitude: overrides.latitude ?? 10.7202,
    longitude: overrides.longitude ?? 122.5621,
    locationIsKnown: overrides.locationIsKnown ?? true,
    address: overrides.address || 'Test Address, Iloilo City',
    barangay: overrides.barangay || 'City Proper - Calle Real',
    city: 'Iloilo City',
    status: overrides.status || 'Pending',
    priority: overrides.priority || (overrides.category === 'Fire' ? 'High' : 'Standard'),
    assignedAgency: overrides.assignedAgency || null,
    assignedResponderId: overrides.assignedResponderId || null,
    resolutionNotes: overrides.resolutionNotes || null,
    statusHistory: overrides.statusHistory || [{
      status: 'Pending',
      changedById: 'citizen-123',
      changedByName: 'Test Citizen',
      timestamp: now,
      note: 'Incident report submitted.'
    }],
    coReporters: [],
    incidentTime: overrides.incidentTime !== undefined ? overrides.incidentTime : now,
    createdAt: now,
    updatedAt: now,
  };
}

function buildUser(overrides = {}) {
  return {
    uid: overrides.uid || 'user-123',
    email: overrides.email || 'test@example.com',
    fullName: overrides.fullName || 'Test User',
    phoneNumber: overrides.phoneNumber || '+639171234567',
    role: overrides.role || 'citizen',
    barangay: overrides.barangay || 'City Proper - Calle Real',
    isActive: overrides.isActive ?? true,
    createdAt: new Date(),
  };
}

describe('Firestore Security Rules', function() {
  this.timeout(30000);

  let testEnv;

  before(async function() {
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        rules: require('fs').readFileSync(
          require('path').resolve(__dirname, '../../firestore.rules'),
          'utf8'
        ),
        host: '127.0.0.1',
        port: 8080,
      },
    });

    await testEnv.clearFirestore();
  });

  after(async function() {
    await testEnv.cleanup();
  });

  beforeEach(async function() {
    await testEnv.clearFirestore();
  });

  async function seedIncident(incidentData) {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await context.firestore().collection('incidents').doc(incidentData.id).set(incidentData);
    });
  }

  async function seedUser(userData) {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await context.firestore().collection('users').doc(userData.uid).set(userData);
    });
  }

  describe('Staff Role Authorization', function() {

    it('allows authenticated dispatcher to read all incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-001', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-001' });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });

    it('allows authenticated admin to read all incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-001', {
        role: 'admin',
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-002' });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });

    it('allows authenticated agency to read assigned incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-001', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-003',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });

    it('denies unauthenticated access to incidents', async function() {
      const ctx = createUnauthContext(testEnv);
      const incident = buildIncident({ id: 'INC-004' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies access with invalid role claim', async function() {
      const ctx = await createAuthContext(testEnv, 'invalid-001', {
        role: 'invalid-role',
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-005' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies access with missing role claim', async function() {
      const ctx = await createAuthContext(testEnv, 'norole-001', {
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-006' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });
  });

  describe('Agency Isolation', function() {

    it('allows Agency A to read its assigned incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-ICER-001',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.equal(snap.data().assignedAgency, 'ICER');
    });

    it('denies Agency A from reading Agency B incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-BFP-001',
        assignedAgency: 'BFP',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies Agency A from updating Agency B incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-BFP-002',
        assignedAgency: 'BFP',
        status: 'Dispatched',
      });
      await seedIncident(incident);

      await assertFails(
        ctx.firestore().collection('incidents').doc(incident.id).update({
          status: 'Acknowledged',
          statusHistory: incident.statusHistory.concat({
            status: 'Acknowledged',
            changedById: 'agency-icer',
            changedByName: 'ICER Responder',
            timestamp: new Date(),
          }),
          updatedAt: new Date(),
        })
      );
    });

    it('denies Agency A from reading unassigned incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-UNASSIGNED-001',
        assignedAgency: null,
        status: 'Pending',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('allows dispatcher to read all agency incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-001', {
        role: 'dispatcher',
        isActive: true,
      });

      const incidents = [
        buildIncident({ id: 'INC-ICER-002', assignedAgency: 'ICER' }),
        buildIncident({ id: 'INC-BFP-002', assignedAgency: 'BFP' }),
        buildIncident({ id: 'INC-PNP-001', assignedAgency: 'PNP' }),
      ];

      for (const inc of incidents) {
        await seedIncident(inc);
      }

      const db = ctx.firestore();
      for (const inc of incidents) {
        const snap = await assertSucceeds(db.collection('incidents').doc(inc.id).get());
        assert.exists(snap.data());
      }
    });

    it('allows admin to read all agency incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-001', {
        role: 'admin',
        isActive: true,
      });

      const incidents = [
        buildIncident({ id: 'INC-ICER-003', assignedAgency: 'ICER' }),
        buildIncident({ id: 'INC-BFP-003', assignedAgency: 'BFP' }),
      ];

      for (const inc of incidents) {
        await seedIncident(inc);
      }

      const db = ctx.firestore();
      for (const inc of incidents) {
        const snap = await assertSucceeds(db.collection('incidents').doc(inc.id).get());
        assert.exists(snap.data());
      }
    });
  });

  describe('Staff isActive Claim Enforcement', function() {

    it('allows dispatcher with isActive: true', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-active', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-ACTIVE-001' });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });

    it('denies dispatcher with isActive: false', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-inactive', {
        role: 'dispatcher',
        isActive: false,
      });

      const incident = buildIncident({ id: 'INC-ACTIVE-002' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies dispatcher with missing isActive claim', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-noactive', {
        role: 'dispatcher',
      });

      const incident = buildIncident({ id: 'INC-ACTIVE-003' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies agency with isActive: false', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-inactive', {
        role: 'agency',
        agency: 'ICER',
        isActive: false,
      });

      const incident = buildIncident({
        id: 'INC-ACTIVE-004',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies admin with isActive: false', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-inactive', {
        role: 'admin',
        isActive: false,
      });

      const incident = buildIncident({ id: 'INC-ACTIVE-005' });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies staff with isActive: false from updating incidents', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-inactive-update', {
        role: 'dispatcher',
        isActive: false,
      });

      const incident = buildIncident({
        id: 'INC-ACTIVE-006',
        status: 'Verified',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Dispatched',
        assignedAgency: 'ICER',
        statusHistory: incident.statusHistory.concat({
          status: 'Dispatched',
          changedById: 'disp-inactive-update',
          changedByName: 'Dispatcher',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows admin with isActive: true', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-active', {
        role: 'admin',
        isActive: true,
      });

      const incident = buildIncident({ id: 'INC-ACTIVE-007' });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });

    it('allows agency with isActive: true', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-active', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-ACTIVE-008',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.exists(snap.data());
    });
  });

  describe('Citizen Authorization Boundaries', function() {

    it('allows citizen to read own incident', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      await seedUser(buildUser({
        uid: 'citizen-123',
        role: 'citizen',
        isActive: true,
      }));

      const incident = buildIncident({
        id: 'INC-CIT-001',
        reporterId: 'citizen-123',
      });
      await seedIncident(incident);

      const snap = await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).get());
      assert.equal(snap.data().reporterId, 'citizen-123');
    });

    it('denies citizen from reading another citizen incident', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-456', {
        role: 'citizen',
      });

      await seedUser(buildUser({
        uid: 'citizen-456',
        role: 'citizen',
        isActive: true,
      }));

      const incident = buildIncident({
        id: 'INC-CIT-002',
        reporterId: 'citizen-123',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).get());
    });

    it('denies citizen from creating incident without photoUrl', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-789', {
        role: 'citizen',
      });

      await seedUser(buildUser({
        uid: 'citizen-789',
        role: 'citizen',
        isActive: true,
      }));

      const incident = buildIncident({
        id: 'INC-CIT-003',
        reporterId: 'citizen-789',
        photoUrl: '',
      });

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).set(incident));
    });

    it('denies citizen from creating incident with null photoUrl', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-999', {
        role: 'citizen',
      });

      await seedUser(buildUser({
        uid: 'citizen-999',
        role: 'citizen',
        isActive: true,
      }));

      const incidentData = buildIncident({
        id: 'INC-CIT-004',
        reporterId: 'citizen-999',
      });
      delete incidentData.photoUrl;

      await assertFails(ctx.firestore().collection('incidents').doc(incidentData.id).set(incidentData));
    });

    it('allows citizen to create incident with valid photoUrl', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-111', {
        role: 'citizen',
        phone_number: '+639171234567',
      });

      await seedUser(buildUser({
        uid: 'citizen-111',
        role: 'citizen',
        phoneNumber: '+639171234567',
        isActive: true,
      }));

      const now = new Date();
      const incident = {
        id: 'INC-CIT-005',
        reporterId: 'citizen-111',
        reporterName: 'Test Citizen',
        reporterPhone: '+639171234567',
        category: 'Fire',
        description: 'A test incident description that is long enough.',
        photoUrl: 'https://storage.example.com/valid-photo.jpg',
        latitude: 10.7202,
        longitude: 122.5621,
        locationIsKnown: true,
        address: 'Test Address, Iloilo City',
        barangay: 'City Proper - Calle Real',
        city: 'Iloilo City',
        status: 'Pending',
        priority: 'High',
        assignedAgency: null,
        assignedResponderId: null,
        resolutionNotes: null,
        statusHistory: [{
          status: 'Pending',
          changedById: 'citizen-111',
          changedByName: 'Test Citizen',
          timestamp: now,
          note: 'Incident report submitted.',
        }],
        coReporters: [],
        incidentTime: now,
        createdAt: now,
        updatedAt: now,
      };

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).set(incident));
    });

    it('denies citizen from updating incident status', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-222', {
        role: 'citizen',
      });

      await seedUser(buildUser({
        uid: 'citizen-222',
        role: 'citizen',
        isActive: true,
      }));

      const incident = buildIncident({
        id: 'INC-CIT-006',
        reporterId: 'citizen-222',
        status: 'Pending',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Verified',
        updatedAt: new Date(),
      }));
    });
  });

  describe('Citizen Incident Submission Sequence (NEW-001 Regression)', function() {
    const reporterUid = 'citizen-new001-reporter';
    const otherUid = 'citizen-new001-other';
    const draftIncidentId = 'INC-NEW001-DRAFT-001';

    async function seedActiveCitizens() {
      await seedUser(buildUser({
        uid: reporterUid,
        phoneNumber: '+639171112222',
        role: 'citizen',
        isActive: true,
      }));
      await seedUser(buildUser({
        uid: otherUid,
        phoneNumber: '+639183334444',
        role: 'citizen',
        isActive: true,
      }));
    }

    function buildClientSubmissionPayload(incidentId = draftIncidentId, uid = reporterUid) {
      const now = new Date();
      return {
        id: incidentId,
        reporterId: uid,
        reporterName: 'Test Citizen',
        reporterPhone: '+639171112222',
        category: 'Fire',
        description: 'Smoke and flames reported near the corner store.',
        photoUrl: `https://storage.example.com/incident_photos/${incidentId}/${uid}_1700000000000.jpg`,
        latitude: 10.7202,
        longitude: 122.5621,
        locationIsKnown: true,
        address: 'Calle Real, Iloilo City',
        barangay: 'City Proper - Calle Real',
        city: 'Iloilo City',
        status: 'Pending',
        priority: 'High',
        assignedAgency: null,
        assignedResponderId: null,
        resolutionNotes: null,
        statusHistory: [{
          status: 'Pending',
          changedById: uid,
          changedByName: 'Test Citizen',
          timestamp: now,
          note: 'Incident report submitted.',
        }],
        coReporters: [],
        incidentTime: now,
        createdAt: firebase.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
      };
    }

    it('Test 1: denies authenticated citizen from reading a nonexistent incident document', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });

      await assertFails(
        reporterCtx.firestore().collection('incidents').doc(draftIncidentId).get()
      );
    });

    it('Test 2: allows citizen to create a fresh incident with a new ID without a pre-create read', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const payload = buildClientSubmissionPayload();

      await assertSucceeds(
        reporterCtx.firestore().collection('incidents').doc(draftIncidentId).set(payload)
      );
    });

    it('Test 3: allows reporting citizen to read their own incident after creation', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const db = reporterCtx.firestore();
      const ref = db.collection('incidents').doc(draftIncidentId);

      await assertSucceeds(ref.set(buildClientSubmissionPayload()));
      const snap = await assertSucceeds(ref.get());
      assert.isTrue(snap.exists);
      assert.equal(snap.data().id, draftIncidentId);
      assert.equal(snap.data().reporterId, reporterUid);
    });

    it('Test 4: denies a different citizen from reading the created incident', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const otherCtx = await createAuthContext(testEnv, otherUid, {
        phone_number: '+639183334444',
      });

      await assertSucceeds(
        reporterCtx.firestore().collection('incidents').doc(draftIncidentId).set(
          buildClientSubmissionPayload()
        )
      );

      await assertFails(
        otherCtx.firestore().collection('incidents').doc(draftIncidentId).get()
      );
    });

    it('Test 5: denies retry write when original citizen submits the same incident ID again', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const db = reporterCtx.firestore();
      const ref = db.collection('incidents').doc(draftIncidentId);

      await assertSucceeds(ref.set(buildClientSubmissionPayload()));

      await assertFails(ref.set(buildClientSubmissionPayload()));
    });

    it('Test 6: allows original citizen recovery read after duplicate write is denied', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const db = reporterCtx.firestore();
      const ref = db.collection('incidents').doc(draftIncidentId);
      const payload = buildClientSubmissionPayload();

      await assertSucceeds(ref.set(payload));
      await assertFails(ref.set(buildClientSubmissionPayload()));

      const recovered = await assertSucceeds(ref.get());
      assert.isTrue(recovered.exists);
      assert.equal(recovered.data().id, draftIncidentId);
      assert.equal(recovered.data().reporterId, reporterUid);
      assert.equal(recovered.data().photoUrl, payload.photoUrl);
      assert.equal(recovered.data().description, payload.description);
    });

    it('Test 7: denies a different citizen from performing recovery read on another citizen incident', async function() {
      await seedActiveCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639171112222',
      });
      const otherCtx = await createAuthContext(testEnv, otherUid, {
        phone_number: '+639183334444',
      });
      const otherDb = otherCtx.firestore();
      const otherRef = otherDb.collection('incidents').doc(draftIncidentId);

      await assertSucceeds(
        reporterCtx.firestore().collection('incidents').doc(draftIncidentId).set(
          buildClientSubmissionPayload()
        )
      );

      await assertFails(otherRef.set(buildClientSubmissionPayload(draftIncidentId, otherUid)));
      await assertFails(otherRef.get());
    });
  });

  describe('Incident Date/Time Integrity (P1.2-C Option A)', function() {
    const reporterUid = 'citizen-p12c-reporter';
    const otherUid = 'citizen-p12c-other';

    async function seedCitizens() {
      await seedUser(buildUser({
        uid: reporterUid,
        phoneNumber: '+639175551111',
        role: 'citizen',
        isActive: true,
      }));
      await seedUser(buildUser({
        uid: otherUid,
        phoneNumber: '+639175552222',
        role: 'citizen',
        isActive: true,
      }));
    }

    function buildValidIncidentTimePayload(incidentId, incidentTimeValue, uid = reporterUid) {
      const now = new Date();
      return {
        id: incidentId,
        reporterId: uid,
        reporterName: 'Test Citizen',
        reporterPhone: '+639175551111',
        category: 'Fire',
        description: 'Smoke observed from warehouse roof in Jaro.',
        photoUrl: 'https://storage.example.com/incident_photos/' + incidentId + '/' + uid + '_1700000000000.jpg',
        latitude: 10.7202,
        longitude: 122.5621,
        locationIsKnown: true,
        address: 'Lopez Jaena St., Jaro',
        barangay: 'Jaro - Plaza Rizal',
        city: 'Iloilo City',
        status: 'Pending',
        priority: 'High',
        assignedAgency: null,
        assignedResponderId: null,
        resolutionNotes: null,
        statusHistory: [{
          status: 'Pending',
          changedById: uid,
          changedByName: 'Test Citizen',
          timestamp: now,
          note: 'Incident report submitted.',
        }],
        coReporters: [],
        incidentTime: incidentTimeValue,
        createdAt: firebase.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
      };
    }

    it('Test 20: allows citizen to create an incident with a valid past incidentTime', async function() {
      await seedCitizens();
      const ctx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const occurredAt = new Date(Date.now() - 30 * 60 * 1000);
      const ref = ctx.firestore().collection('incidents').doc('INC-TIME-001');

      await assertSucceeds(ref.set(buildValidIncidentTimePayload('INC-TIME-001', occurredAt)));
      const snap = await assertSucceeds(ref.get());
      assert.isTrue(snap.exists);
      assert.equal(snap.data().incidentTime.toMillis(), occurredAt.getTime());
    });

    it('Test 21: denies citizen from creating an incident with a future incidentTime', async function() {
      await seedCitizens();
      const ctx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const futureTime = new Date(Date.now() + 10 * 60 * 1000);

      await assertFails(
        ctx.firestore().collection('incidents').doc('INC-TIME-FUTURE').set(
          buildValidIncidentTimePayload('INC-TIME-FUTURE', futureTime)
        )
      );
    });

    it('Test 21a: allows citizen to create an incident with incidentTime within +2 minute clock-skew tolerance', async function() {
      await seedCitizens();
      const ctx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const slightSkewTime = new Date(Date.now() + 90 * 1000);
      const ref = ctx.firestore().collection('incidents').doc('INC-TIME-SKEW-OK');

      await assertSucceeds(
        ref.set(buildValidIncidentTimePayload('INC-TIME-SKEW-OK', slightSkewTime))
      );
      const snap = await assertSucceeds(ref.get());
      assert.isTrue(snap.exists);
      assert.equal(snap.data().incidentTime.toMillis(), slightSkewTime.getTime());
    });

    it('Test 21b: denies citizen from creating an incident with incidentTime exceeding +2 minute clock-skew tolerance', async function() {
      await seedCitizens();
      const ctx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const beyondSkewTime = new Date(Date.now() + 3 * 60 * 1000);

      await assertFails(
        ctx.firestore().collection('incidents').doc('INC-TIME-SKEW-DENY').set(
          buildValidIncidentTimePayload('INC-TIME-SKEW-DENY', beyondSkewTime)
        )
      );
    });

    it('Test 22: denies citizen from submitting invalid type or missing incidentTime', async function() {
      await seedCitizens();
      const ctx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const db = ctx.firestore();

      await assertFails(
        db.collection('incidents').doc('INC-TIME-STR').set(
          buildValidIncidentTimePayload('INC-TIME-STR', '2026-12-06T12:00:00.000Z')
        )
      );

      const missingPayload = buildValidIncidentTimePayload('INC-TIME-MISS', new Date(Date.now() - 60000));
      delete missingPayload.incidentTime;
      await assertFails(
        db.collection('incidents').doc('INC-TIME-MISS').set(missingPayload)
      );
    });

    it('Test 23: denies citizen and staff from modifying protected incidentTime or createdAt timestamps', async function() {
      await seedCitizens();
      const occurredAt = new Date(Date.now() - 60 * 60 * 1000);
      await seedIncident(buildIncident({
        id: 'INC-TIME-IMMUT',
        reporterId: reporterUid,
        incidentTime: occurredAt,
        status: 'Pending',
      }));

      const citizenCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      await assertFails(
        citizenCtx.firestore().collection('incidents').doc('INC-TIME-IMMUT').update({
          incidentTime: new Date(Date.now() - 120 * 60 * 1000),
          createdAt: new Date(Date.now() - 120 * 60 * 1000),
        })
      );

      const dispCtx = await createAuthContext(testEnv, 'disp-p12c', {
        role: 'dispatcher',
        isActive: true,
      });
      const now = new Date();
      await assertFails(
        dispCtx.firestore().collection('incidents').doc('INC-TIME-IMMUT').update({
          status: 'Verified',
          incidentTime: new Date(Date.now() - 120 * 60 * 1000),
          statusHistory: [
            {
              status: 'Pending',
              changedById: 'citizen-123',
              changedByName: 'Test Citizen',
              timestamp: now,
              note: 'Incident report submitted.',
            },
            {
              status: 'Verified',
              changedById: 'disp-p12c',
              changedByName: 'Dispatcher',
              timestamp: now,
              note: 'Verified.',
            },
          ],
          updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
        })
      );
    });

    it('Test 24: preserves citizen ownership isolation on incidents with incidentTime', async function() {
      await seedCitizens();
      const reporterCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const otherCtx = await createAuthContext(testEnv, otherUid, {
        phone_number: '+639175552222',
      });
      const reporterDb = reporterCtx.firestore();
      const otherDb = otherCtx.firestore();

      await assertSucceeds(
        reporterDb.collection('incidents').doc('INC-TIME-OWN').set(
          buildValidIncidentTimePayload('INC-TIME-OWN', new Date(Date.now() - 60000))
        )
      );

      await assertSucceeds(
        reporterDb.collection('incidents').doc('INC-TIME-OWN').get()
      );
      await assertFails(
        otherDb.collection('incidents').doc('INC-TIME-OWN').get()
      );
    });

    it('Test 25: keeps legacy incidents without incidentTime readable and updatable by authorized roles', async function() {
      await seedCitizens();
      const legacyDoc = buildIncident({
        id: 'INC-LEGACY-NO-TIME',
        reporterId: reporterUid,
        status: 'Pending',
      });
      delete legacyDoc.incidentTime;
      await seedIncident(legacyDoc);

      const citizenCtx = await createAuthContext(testEnv, reporterUid, {
        phone_number: '+639175551111',
      });
      const legacySnap = await assertSucceeds(
        citizenCtx.firestore().collection('incidents').doc('INC-LEGACY-NO-TIME').get()
      );
      assert.isTrue(legacySnap.exists);
      assert.isUndefined(legacySnap.data().incidentTime);

      const dispCtx = await createAuthContext(testEnv, 'disp-legacy', {
        role: 'dispatcher',
        isActive: true,
      });
      const dispDb = dispCtx.firestore();
      const dispSnap = await assertSucceeds(
        dispDb.collection('incidents').doc('INC-LEGACY-NO-TIME').get()
      );
      const existingHistory = dispSnap.data().statusHistory;
      await assertSucceeds(
        dispDb.collection('incidents').doc('INC-LEGACY-NO-TIME').update({
          status: 'Verified',
          priority: 'High',
          statusHistory: [
            ...existingHistory,
            {
              status: 'Verified',
              changedById: 'disp-legacy',
              changedByName: 'Dispatcher Legacy',
              timestamp: new Date(),
              note: 'Verified legacy report.',
            },
          ],
          updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
        })
      );
    });

    it('Test 26: denies unauthenticated users from reading or writing incidents with incidentTime', async function() {
      await seedIncident(buildIncident({
        id: 'INC-TIME-UNAUTH',
        reporterId: reporterUid,
        incidentTime: new Date(Date.now() - 60000),
      }));
      const unauthCtx = testEnv.unauthenticatedContext();
      const unauthDb = unauthCtx.firestore();

      await assertFails(
        unauthDb.collection('incidents').doc('INC-TIME-UNAUTH').get()
      );
      await assertFails(
        unauthDb.collection('incidents').doc('INC-TIME-UNAUTH-NEW').set(
          buildValidIncidentTimePayload('INC-TIME-UNAUTH-NEW', new Date(Date.now() - 60000))
        )
      );
    });
  });

  describe('Dispatcher Incident Transitions', function() {

    it('allows dispatcher to verify pending incident', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-verify', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-TRANS-001',
        status: 'Pending',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Verified',
        priority: 'High',
        statusHistory: incident.statusHistory.concat({
          status: 'Verified',
          changedById: 'disp-verify',
          changedByName: 'Dispatcher',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows dispatcher to reject pending incident', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-reject', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-TRANS-002',
        status: 'Pending',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Rejected',
        resolutionNotes: 'Duplicate report',
        statusHistory: incident.statusHistory.concat({
          status: 'Rejected',
          changedById: 'disp-reject',
          changedByName: 'Dispatcher',
          timestamp: new Date(),
          note: 'Duplicate report',
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows dispatcher to dispatch verified incident with agency', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-dispatch', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-TRANS-003',
        status: 'Verified',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Dispatched',
        assignedAgency: 'ICER',
        assignedResponderId: 'UNIT-001',
        statusHistory: incident.statusHistory.concat({
          status: 'Dispatched',
          changedById: 'disp-dispatch',
          changedByName: 'Dispatcher',
          timestamp: new Date(),
          note: 'Assigned to ICER (UNIT-001).',
        }),
        updatedAt: new Date(),
      }));
    });

    it('denies dispatcher from dispatching without agency', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-dispatch-noagency', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-TRANS-004',
        status: 'Verified',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Dispatched',
        assignedAgency: '',
        statusHistory: incident.statusHistory.concat({
          status: 'Dispatched',
          changedById: 'disp-dispatch-noagency',
          changedByName: 'Dispatcher',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('denies invalid transition from verified to pending', async function() {
      const ctx = await createAuthContext(testEnv, 'disp-invalid', {
        role: 'dispatcher',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-TRANS-005',
        status: 'Verified',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Pending',
        updatedAt: new Date(),
      }));
    });
  });

  describe('Agency Incident Transitions', function() {

    it('allows agency to acknowledge dispatched incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-ack', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-001',
        status: 'Dispatched',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Acknowledged',
        statusHistory: incident.statusHistory.concat({
          status: 'Acknowledged',
          changedById: 'agency-ack',
          changedByName: 'ICER Responder',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows agency to start progress on acknowledged incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-progress', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-002',
        status: 'Acknowledged',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'InProgress',
        statusHistory: incident.statusHistory.concat({
          status: 'InProgress',
          changedById: 'agency-progress',
          changedByName: 'ICER Responder',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows agency to add progress note on in-progress incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-note', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-003',
        status: 'InProgress',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'InProgress',
        statusHistory: incident.statusHistory.concat({
          status: 'InProgress',
          changedById: 'agency-note',
          changedByName: 'ICER Responder',
          timestamp: new Date(),
          note: 'On scene, assessing situation.',
        }),
        updatedAt: new Date(),
      }));
    });

    it('allows agency to resolve in-progress incident with resolution notes', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-resolve', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-004',
        status: 'InProgress',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertSucceeds(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Resolved',
        resolutionNotes: 'Fire extinguished, no injuries.',
        statusHistory: incident.statusHistory.concat({
          status: 'Resolved',
          changedById: 'agency-resolve',
          changedByName: 'ICER Responder',
          timestamp: new Date(),
          note: 'Fire extinguished, no injuries.',
        }),
        updatedAt: new Date(),
      }));
    });

    it('denies agency from resolving without resolution notes', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-resolve-nonote', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-005',
        status: 'InProgress',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Resolved',
        statusHistory: incident.statusHistory.concat({
          status: 'Resolved',
          changedById: 'agency-resolve-nonote',
          changedByName: 'ICER Responder',
          timestamp: new Date(),
        }),
        updatedAt: new Date(),
      }));
    });

    it('denies agency from updating another agency incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-other', {
        role: 'agency',
        agency: 'BFP',
        isActive: true,
      });

      const incident = buildIncident({
        id: 'INC-AGENCY-006',
        status: 'Dispatched',
        assignedAgency: 'ICER',
      });
      await seedIncident(incident);

      await assertFails(ctx.firestore().collection('incidents').doc(incident.id).update({
        status: 'Acknowledged',
        updatedAt: new Date(),
      }));
    });
  });

  describe('Citizen Profile Creation (BUG-002 Regression)', function() {

    function buildCitizenSignUpProfilePayload(uid, overrides = {}) {
      return {
        uid,
        phoneNumber: '+639171234567',
        fullName: 'Juan Dela Cruz',
        barangay: 'City Proper - Calle Real',
        role: 'citizen',
        isActive: true,
        createdAt: firebase.firestore.FieldValue.serverTimestamp(),
        ...overrides,
      };
    }

    it('allows phone-verified citizen to create own 7-field profile matching phone_number claim (BUG-002)', async function() {
      const uid = 'citizen-signup-001';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });

      const payload = buildCitizenSignUpProfilePayload(uid);
      await assertSucceeds(ctx.firestore().collection('users').doc(uid).set(payload));
    });

    it('denies email-only user without phone_number claim from creating citizen profile', async function() {
      const uid = 'citizen-email-only';
      const ctx = await createAuthContext(testEnv, uid, {
        email: 'juan.delacruz@example.com',
        email_verified: false,
      });
      const db = ctx.firestore();

      await assertFails(
        db.collection('users').doc(uid).set(buildCitizenSignUpProfilePayload(uid))
      );

      await assertFails(
        db.collection('users').doc(uid).set({
          uid,
          email: 'juan.delacruz@example.com',
          fullName: 'Juan Dela Cruz',
          barangay: 'City Proper - Calle Real',
          role: 'citizen',
          isActive: true,
          createdAt: firebase.firestore.FieldValue.serverTimestamp(),
        })
      );
    });

    it('denies citizen from creating profile with mismatched phoneNumber claim', async function() {
      const uid = 'citizen-signup-002';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });

      const payload = buildCitizenSignUpProfilePayload(uid, {
        phoneNumber: '+639189999999',
      });
      await assertFails(ctx.firestore().collection('users').doc(uid).set(payload));
    });

    it('denies citizen from creating profile with empty fullName or empty barangay', async function() {
      const uid = 'citizen-signup-003';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const db = ctx.firestore();

      await assertFails(
        db.collection('users').doc(uid).set(
          buildCitizenSignUpProfilePayload(uid, { fullName: '' })
        )
      );
      await assertFails(
        db.collection('users').doc(uid).set(
          buildCitizenSignUpProfilePayload(uid, { barangay: '' })
        )
      );
    });

    it('denies citizen from creating another user profile', async function() {
      const uid = 'citizen-signup-001';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });

      const payload = buildCitizenSignUpProfilePayload('citizen-other-999');
      await assertFails(
        ctx.firestore().collection('users').doc('citizen-other-999').set(payload)
      );
    });

    it('denies citizen from assigning themselves a staff role on profile creation', async function() {
      const uid = 'citizen-signup-001';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const citizenDb = ctx.firestore();

      for (const staffRole of ['dispatcher', 'admin', 'agency']) {
        const payload = buildCitizenSignUpProfilePayload(uid, { role: staffRole });
        await assertFails(citizenDb.collection('users').doc(uid).set(payload));
      }
    });

    it('denies citizen from creating an inactive profile', async function() {
      const uid = 'citizen-signup-004';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });

      const payload = buildCitizenSignUpProfilePayload(uid, { isActive: false });
      await assertFails(ctx.firestore().collection('users').doc(uid).set(payload));
    });

    it('preserves profile update restrictions on immutable fields', async function() {
      const uid = 'citizen-signup-005';
      await seedUser(buildCitizenSignUpProfilePayload(uid, {
        createdAt: new Date(),
      }));
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const citizenDb = ctx.firestore();

      await assertFails(citizenDb.collection('users').doc(uid).update({ role: 'admin' }));
      await assertFails(citizenDb.collection('users').doc(uid).update({ phoneNumber: '+639180000000' }));
      await assertFails(citizenDb.collection('users').doc(uid).update({ isActive: false }));
      await assertSucceeds(
        citizenDb.collection('users').doc(uid).update({
          fullName: 'Juan Updated',
          barangay: 'Jaro - Plaza Rizal',
        })
      );
    });

    it('denies updating a non-existent citizen profile cleanly', async function() {
      const uid = 'citizen-missing-006';
      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      await assertFails(
        ctx.firestore().collection('users').doc(uid).update({
          fullName: 'Ghost User',
        })
      );
    });
  });

  describe('Retired phone_verifications Collection (BUG-003 Stage C Regression)', function() {
    const phoneId = '+639171234567';

    async function seedLegacyOtp() {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('phone_verifications').doc(phoneId).set({
          phoneNumber: phoneId,
          otp: '123456',
          purpose: 'reset',
          attempts: 0,
          expiresAt: new Date(Date.now() + 300000),
          createdAt: new Date(),
        });
      });
    }

    it('denies unauthenticated read and write to phone_verifications', async function() {
      await seedLegacyOtp();
      const db = testEnv.unauthenticatedContext().firestore();

      await assertFails(db.collection('phone_verifications').doc(phoneId).get());
      await assertFails(db.collection('phone_verifications').doc(phoneId).set({
        phoneNumber: phoneId,
        otp: '654321',
        purpose: 'reset',
        attempts: 0,
        expiresAt: new Date(Date.now() + 300000),
        createdAt: new Date(),
      }));
    });

    it('denies phone-verified citizen from reading, creating, updating, or deleting phone_verifications', async function() {
      await seedLegacyOtp();
      const ctx = await createAuthContext(testEnv, 'citizen-otp-001', {
        phone_number: phoneId,
      });
      const db = ctx.firestore();

      await assertFails(db.collection('phone_verifications').doc(phoneId).get());
      await assertFails(db.collection('phone_verifications').doc('+639179999999').set({
        phoneNumber: '+639179999999',
        otp: '123456',
        purpose: 'reset',
        attempts: 0,
        expiresAt: new Date(Date.now() + 300000),
        createdAt: new Date(),
      }));
      await assertFails(db.collection('phone_verifications').doc(phoneId).update({
        purpose: 'verified',
      }));
      await assertFails(db.collection('phone_verifications').doc(phoneId).delete());
    });

    it('denies admin client SDK access to retired phone_verifications', async function() {
      await seedLegacyOtp();
      const ctx = await createAuthContext(testEnv, 'admin-otp-001', {
        role: 'admin',
        isActive: true,
      });
      const db = ctx.firestore();

      await assertFails(db.collection('phone_verifications').doc(phoneId).get());
      await assertFails(db.collection('phone_verifications').get());
      await assertFails(db.collection('phone_verifications').doc(phoneId).delete());
    });
  });

  describe('Users Read, List, and Delete Authorization (Phase 4D.3)', function() {

    it('allows authenticated user to get own profile', async function() {
      await seedUser(buildUser({
        uid: 'citizen-u1',
        role: 'citizen',
        isActive: true,
      }));
      const ctx = await createAuthContext(testEnv, 'citizen-u1', {
        phone_number: '+639171234567',
      });
      const db = ctx.firestore();

      const snap = await assertSucceeds(db.collection('users').doc('citizen-u1').get());
      assert.equal(snap.data().uid, 'citizen-u1');
    });

    it('denies authenticated user from getting another user profile', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));
      await seedUser(buildUser({ uid: 'citizen-u2', role: 'citizen', isActive: true }));
      const ctx = await createAuthContext(testEnv, 'citizen-u1', {
        phone_number: '+639171234567',
      });
      const db = ctx.firestore();

      await assertFails(db.collection('users').doc('citizen-u2').get());
    });

    it('denies non-admin staff (dispatcher and agency) from getting another user profile', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));

      const dispCtx = await createAuthContext(testEnv, 'disp-u1', {
        role: 'dispatcher',
        isActive: true,
      });
      const agencyCtx = await createAuthContext(testEnv, 'agency-u1', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      await assertFails(dispCtx.firestore().collection('users').doc('citizen-u1').get());
      await assertFails(agencyCtx.firestore().collection('users').doc('citizen-u1').get());
    });

    it('allows active admin to get and list user profiles', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));
      await seedUser(buildUser({ uid: 'citizen-u2', role: 'citizen', isActive: true }));

      const adminCtx = await createAuthContext(testEnv, 'admin-u1', {
        role: 'admin',
        isActive: true,
      });
      const db = adminCtx.firestore();

      const docSnap = await assertSucceeds(db.collection('users').doc('citizen-u1').get());
      assert.equal(docSnap.data().uid, 'citizen-u1');

      const listSnap = await assertSucceeds(db.collection('users').get());
      assert.equal(listSnap.size, 2);
    });

    it('denies inactive admin from getting another user profile or listing users', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));

      const inactiveAdminCtx = await createAuthContext(testEnv, 'admin-u-inactive', {
        role: 'admin',
        isActive: false,
      });
      const db = inactiveAdminCtx.firestore();

      await assertFails(db.collection('users').doc('citizen-u1').get());
      await assertFails(db.collection('users').get());
    });

    it('denies citizen, dispatcher, and agency from listing users', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));

      const citizenCtx = await createAuthContext(testEnv, 'citizen-u1', {
        phone_number: '+639171234567',
      });
      const dispCtx = await createAuthContext(testEnv, 'disp-u2', {
        role: 'dispatcher',
        isActive: true,
      });
      const agencyCtx = await createAuthContext(testEnv, 'agency-u2', {
        role: 'agency',
        agency: 'BFP',
        isActive: true,
      });

      await assertFails(citizenCtx.firestore().collection('users').get());
      await assertFails(dispCtx.firestore().collection('users').get());
      await assertFails(agencyCtx.firestore().collection('users').get());
    });

    it('denies unauthenticated user from getting or listing users', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));
      const db = createUnauthContext(testEnv).firestore();

      await assertFails(db.collection('users').doc('citizen-u1').get());
      await assertFails(db.collection('users').get());
    });

    it('denies owner and active admin from deleting user profiles', async function() {
      await seedUser(buildUser({ uid: 'citizen-u1', role: 'citizen', isActive: true }));

      const ownerCtx = await createAuthContext(testEnv, 'citizen-u1', {
        phone_number: '+639171234567',
      });
      const adminCtx = await createAuthContext(testEnv, 'admin-u-del', {
        role: 'admin',
        isActive: true,
      });

      await assertFails(ownerCtx.firestore().collection('users').doc('citizen-u1').delete());
      await assertFails(adminCtx.firestore().collection('users').doc('citizen-u1').delete());
    });
  });

  describe('Citizen Profile Update Hardening (UI-01C)', function() {
    function buildBaseCitizenDoc(uid, overrides = {}) {
      return {
        uid,
        phoneNumber: '+639171234567',
        fullName: 'Juan Dela Cruz',
        barangay: 'City Proper - Calle Real',
        role: 'citizen',
        isActive: true,
        createdAt: new Date(Date.now() - 3600 * 1000),
        ...overrides,
      };
    }

    it('1. allows active citizen to update all four permitted profile fields', async function() {
      const uid = 'citizen-ui01c-01';
      await seedUser(buildBaseCitizenDoc(uid));

      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const ref = ctx.firestore().collection('users').doc(uid);

      await assertSucceeds(ref.update({
        fullName: 'Maria Clara Santos',
        barangay: 'Jaro - Plaza Rizal',
        emergencyContactName: 'Pedro Santos',
        emergencyContactPhone: '+639181112222',
      }));

      const snap = await assertSucceeds(ref.get());
      assert.equal(snap.data().fullName, 'Maria Clara Santos');
      assert.equal(snap.data().barangay, 'Jaro - Plaza Rizal');
      assert.equal(snap.data().emergencyContactName, 'Pedro Santos');
      assert.equal(snap.data().emergencyContactPhone, '+639181112222');

      const citizenClaimCtx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
        role: 'citizen',
      });
      await assertSucceeds(citizenClaimCtx.firestore().collection('users').doc(uid).update({
        fullName: 'Maria C. Santos',
      }));
    });

    it('2. allows active citizen to update only fullName and barangay when optional emergency fields are absent (sign-up retry compatibility)', async function() {
      const uid = 'citizen-ui01c-02';
      await seedUser(buildBaseCitizenDoc(uid));

      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const ref = ctx.firestore().collection('users').doc(uid);

      await assertSucceeds(ref.update({
        fullName: 'Juan Retry Name',
        barangay: 'Mandurriao - Bolilao',
      }));

      const snap = await assertSucceeds(ref.get());
      assert.equal(snap.data().fullName, 'Juan Retry Name');
      assert.equal(snap.data().barangay, 'Mandurriao - Bolilao');
      assert.isUndefined(snap.data().emergencyContactName);
      assert.isUndefined(snap.data().emergencyContactPhone);
    });

    it('3. allows active citizen to clear optional emergency contact fields using null', async function() {
      const uid = 'citizen-ui01c-03';
      await seedUser(buildBaseCitizenDoc(uid, {
        emergencyContactName: 'Elena Cruz',
        emergencyContactPhone: '+639179876543',
      }));

      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const ref = ctx.firestore().collection('users').doc(uid);

      await assertSucceeds(ref.update({
        emergencyContactName: null,
        emergencyContactPhone: null,
      }));

      const snap = await assertSucceeds(ref.get());
      assert.isNull(snap.data().emergencyContactName);
      assert.isNull(snap.data().emergencyContactPhone);
    });

    it('4. allows active citizen to clear optional emergency contact fields using FieldValue.delete()', async function() {
      const uid = 'citizen-ui01c-04';
      await seedUser(buildBaseCitizenDoc(uid, {
        emergencyContactName: 'Elena Cruz',
        emergencyContactPhone: '+639179876543',
      }));

      const ctx = await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      });
      const ref = ctx.firestore().collection('users').doc(uid);

      await assertSucceeds(ref.update({
        emergencyContactName: firebase.firestore.FieldValue.delete(),
        emergencyContactPhone: firebase.firestore.FieldValue.delete(),
      }));

      const snap = await assertSucceeds(ref.get());
      assert.isUndefined(snap.data().emergencyContactName);
      assert.isUndefined(snap.data().emergencyContactPhone);
    });

    it('5. denies citizen from updating another user document', async function() {
      const uidA = 'citizen-ui01c-05a';
      const uidB = 'citizen-ui01c-05b';
      await seedUser(buildBaseCitizenDoc(uidA, { phoneNumber: '+639171111111' }));
      await seedUser(buildBaseCitizenDoc(uidB, { phoneNumber: '+639172222222' }));

      const ctxA = await createAuthContext(testEnv, uidA, {
        phone_number: '+639171111111',
      });

      await assertFails(ctxA.firestore().collection('users').doc(uidB).update({
        fullName: 'Hijacked Name',
      }));
    });

    it('6. denies unauthenticated client from updating a citizen document', async function() {
      const uid = 'citizen-ui01c-06';
      await seedUser(buildBaseCitizenDoc(uid));

      const unauthDb = createUnauthContext(testEnv).firestore();
      await assertFails(unauthDb.collection('users').doc(uid).update({
        fullName: 'Anonymous Edit',
      }));
    });

    it('7. denies citizen from changing role (isolated and bundled with valid fullName)', async function() {
      const uid = 'citizen-ui01c-07';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ role: 'admin' }));
      await assertFails(ref.update({ role: 'dispatcher' }));
      await assertFails(ref.update({ fullName: 'Valid Citizen', role: 'admin' }));
    });

    it('8. denies citizen from changing phoneNumber (isolated and bundled with valid fullName)', async function() {
      const uid = 'citizen-ui01c-08';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ phoneNumber: '+639189999999' }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        phoneNumber: '+639189999999',
      }));
    });

    it('9. denies citizen from changing uid (isolated and bundled)', async function() {
      const uid = 'citizen-ui01c-09';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ uid: 'citizen-spoofed-uid' }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        uid: 'citizen-spoofed-uid',
      }));
    });

    it('10. denies citizen from changing isActive (isolated and bundled)', async function() {
      const uid = 'citizen-ui01c-10';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ isActive: false }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        isActive: false,
      }));
    });

    it('11. denies citizen from changing createdAt (isolated and bundled)', async function() {
      const uid = 'citizen-ui01c-11';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);
      const tamperedTime = new Date(Date.now() - 86400 * 1000);

      await assertFails(ref.update({ createdAt: tamperedTime }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        createdAt: tamperedTime,
      }));
    });

    it('12. denies citizen from changing email or department (isolated and bundled)', async function() {
      const uid = 'citizen-ui01c-12';
      await seedUser(buildBaseCitizenDoc(uid, {
        email: 'citizen@sugid.local',
        department: 'none',
      }));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ email: 'changed@example.com' }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        email: 'changed@example.com',
      }));
      await assertFails(ref.update({ department: 'BFP' }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        department: 'BFP',
      }));
    });

    it('13. denies citizen from introducing unknown fields (isolated and bundled)', async function() {
      const uid = 'citizen-ui01c-13';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ injectedField: 'unexpected' }));
      await assertFails(ref.update({
        fullName: 'Valid Citizen',
        isAdmin: true,
      }));
    });

    it('14. denies inactive citizen (isActive: false) from updating their profile', async function() {
      const uid = 'citizen-ui01c-14';
      await seedUser(buildBaseCitizenDoc(uid, { isActive: false }));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();

      await assertFails(db.collection('users').doc(uid).update({
        fullName: 'Should Fail',
        barangay: 'La Paz - Ticud',
      }));
    });

    it('15. denies updating a user document with non-citizen role (dispatcher, admin, agency) through the citizen path', async function() {
      for (const nonCitizenRole of ['dispatcher', 'admin', 'agency']) {
        const uid = `staff-doc-${nonCitizenRole}-15`;
        await seedUser(buildBaseCitizenDoc(uid, {
          role: nonCitizenRole,
          isActive: true,
        }));

        const db = (await createAuthContext(testEnv, uid, {
          phone_number: '+639171234567',
        })).firestore();

        await assertFails(db.collection('users').doc(uid).update({
          fullName: 'Should Not Update Staff Doc',
        }));
      }
    });

    it('16. denies staff custom-role claim holder (dispatcher, admin, agency) from updating a citizen profile through this path', async function() {
      for (const staffRole of ['dispatcher', 'admin', 'agency']) {
        const uid = `staff-claim-${staffRole}-16`;
        await seedUser(buildBaseCitizenDoc(uid, {
          role: 'citizen',
          isActive: true,
        }));

        const claims = {
          role: staffRole,
          isActive: true,
        };
        if (staffRole === 'agency') {
          claims.agency = 'ICER';
        }
        const db = (await createAuthContext(testEnv, uid, claims)).firestore();

        await assertFails(db.collection('users').doc(uid).update({
          fullName: 'Staff Claim Blocked',
        }));
      }
    });

    it('17. rejects non-string values (number, boolean, map, list) for all four profile fields and null/delete on required fields', async function() {
      const uid = 'citizen-ui01c-17';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      const fields = [
        'fullName',
        'barangay',
        'emergencyContactName',
        'emergencyContactPhone',
      ];
      const invalidValues = [
        12345,
        true,
        { nested: 'object' },
        ['array-item'],
      ];

      for (const field of fields) {
        for (const badVal of invalidValues) {
          await assertFails(ref.update({ [field]: badVal }));
        }
      }

      await assertFails(ref.update({ fullName: null }));
      await assertFails(ref.update({ barangay: null }));
      await assertFails(ref.update({ fullName: firebase.firestore.FieldValue.delete() }));
      await assertFails(ref.update({ barangay: firebase.firestore.FieldValue.delete() }));
    });

    it('18. rejects empty and whitespace-only required fields (fullName, barangay)', async function() {
      const uid = 'citizen-ui01c-18';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ fullName: '' }));
      await assertFails(ref.update({ fullName: '   ' }));
      await assertFails(ref.update({ barangay: '' }));
      await assertFails(ref.update({ barangay: '   ' }));
    });

    it('19. rejects empty and whitespace-only optional fields (emergencyContactName, emergencyContactPhone)', async function() {
      const uid = 'citizen-ui01c-19';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ emergencyContactName: '' }));
      await assertFails(ref.update({ emergencyContactName: '   ' }));
      await assertFails(ref.update({ emergencyContactPhone: '' }));
      await assertFails(ref.update({ emergencyContactPhone: '   ' }));
    });

    it('20. rejects values exceeding length limits (121/121/121/41) and allows exact boundary lengths (120/120/120/40)', async function() {
      const uid = 'citizen-ui01c-20';
      await seedUser(buildBaseCitizenDoc(uid));

      const db = (await createAuthContext(testEnv, uid, {
        phone_number: '+639171234567',
      })).firestore();
      const ref = db.collection('users').doc(uid);

      await assertFails(ref.update({ fullName: 'A'.repeat(121) }));
      await assertFails(ref.update({ barangay: 'B'.repeat(121) }));
      await assertFails(ref.update({ emergencyContactName: 'C'.repeat(121) }));
      await assertFails(ref.update({ emergencyContactPhone: '9'.repeat(41) }));

      const maxFullName = 'A'.repeat(120);
      const maxBarangay = 'B'.repeat(120);
      const maxContactName = 'C'.repeat(120);
      const maxContactPhone = '9'.repeat(40);

      await assertSucceeds(ref.update({
        fullName: maxFullName,
        barangay: maxBarangay,
        emergencyContactName: maxContactName,
        emergencyContactPhone: maxContactPhone,
      }));

      const snap = await assertSucceeds(ref.get());
      assert.equal(snap.data().fullName.length, 120);
      assert.equal(snap.data().barangay.length, 120);
      assert.equal(snap.data().emergencyContactName.length, 120);
      assert.equal(snap.data().emergencyContactPhone.length, 40);
    });
  });

  describe('Advisories Authorization (Phase 4D.3)', function() {

    function buildAdvisory(overrides = {}) {
      return {
        id: overrides.id || 'ADV-2026-001',
        title: overrides.title || 'Heavy Rainfall Advisory',
        body: overrides.body || 'Expect localized flooding in low-lying barangays.',
        severity: overrides.severity || 'Warning',
        isActive: overrides.isActive ?? true,
        createdAt: overrides.createdAt || new Date(),
      };
    }

    async function seedAdvisory(advisoryData) {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('advisories').doc(advisoryData.id).set(advisoryData);
      });
    }

    it('allows unauthenticated user and citizen to get and list advisories', async function() {
      const advisory = buildAdvisory({ id: 'ADV-PUB-001' });
      await seedAdvisory(advisory);

      const unauthDb = createUnauthContext(testEnv).firestore();
      const unauthDoc = await assertSucceeds(unauthDb.collection('advisories').doc(advisory.id).get());
      assert.equal(unauthDoc.data().title, advisory.title);
      const unauthList = await assertSucceeds(unauthDb.collection('advisories').get());
      assert.equal(unauthList.size, 1);

      const citizenCtx = await createAuthContext(testEnv, 'citizen-adv-001', {
        phone_number: '+639171234567',
      });
      const citizenDb = citizenCtx.firestore();
      await assertSucceeds(citizenDb.collection('advisories').doc(advisory.id).get());
      await assertSucceeds(citizenDb.collection('advisories').get());
    });

    it('allows active admin to create, update, and delete advisories', async function() {
      const adminCtx = await createAuthContext(testEnv, 'admin-adv-001', {
        role: 'admin',
        isActive: true,
      });
      const db = adminCtx.firestore();
      const advisory = buildAdvisory({ id: 'ADV-ADMIN-001' });

      await assertSucceeds(db.collection('advisories').doc(advisory.id).set(advisory));
      await assertSucceeds(db.collection('advisories').doc(advisory.id).update({
        title: 'Updated Rainfall Advisory',
        isActive: false,
      }));
      await assertSucceeds(db.collection('advisories').doc(advisory.id).delete());
    });

    it('denies unauthenticated user from creating, updating, or deleting advisories', async function() {
      const advisory = buildAdvisory({ id: 'ADV-UNAUTH-001' });
      await seedAdvisory(advisory);
      const db = createUnauthContext(testEnv).firestore();

      await assertFails(db.collection('advisories').doc('ADV-UNAUTH-NEW').set(
        buildAdvisory({ id: 'ADV-UNAUTH-NEW' })
      ));
      await assertFails(db.collection('advisories').doc(advisory.id).update({ isActive: false }));
      await assertFails(db.collection('advisories').doc(advisory.id).delete());
    });

    it('denies citizen from creating, updating, or deleting advisories', async function() {
      const advisory = buildAdvisory({ id: 'ADV-CIT-001' });
      await seedAdvisory(advisory);
      await seedUser(buildUser({ uid: 'citizen-adv-002', role: 'citizen', isActive: true }));

      const citizenCtx = await createAuthContext(testEnv, 'citizen-adv-002', {
        phone_number: '+639171234567',
      });
      const db = citizenCtx.firestore();

      await assertFails(db.collection('advisories').doc('ADV-CIT-NEW').set(
        buildAdvisory({ id: 'ADV-CIT-NEW' })
      ));
      await assertFails(db.collection('advisories').doc(advisory.id).update({ isActive: false }));
      await assertFails(db.collection('advisories').doc(advisory.id).delete());
    });

    it('denies active dispatcher and agency from creating, updating, or deleting advisories', async function() {
      const advisory = buildAdvisory({ id: 'ADV-STAFF-001' });
      await seedAdvisory(advisory);

      const dispDb = (await createAuthContext(testEnv, 'disp-adv-001', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-adv-001', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('advisories').doc('ADV-DISP-NEW').set(
        buildAdvisory({ id: 'ADV-DISP-NEW' })
      ));
      await assertFails(dispDb.collection('advisories').doc(advisory.id).update({ isActive: false }));
      await assertFails(dispDb.collection('advisories').doc(advisory.id).delete());

      await assertFails(agencyDb.collection('advisories').doc('ADV-AGENCY-NEW').set(
        buildAdvisory({ id: 'ADV-AGENCY-NEW' })
      ));
      await assertFails(agencyDb.collection('advisories').doc(advisory.id).update({ isActive: false }));
      await assertFails(agencyDb.collection('advisories').doc(advisory.id).delete());
    });

    it('denies inactive admin from creating, updating, or deleting advisories', async function() {
      const advisory = buildAdvisory({ id: 'ADV-INACTIVE-001' });
      await seedAdvisory(advisory);

      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-adv-inactive', {
        role: 'admin',
        isActive: false,
      })).firestore();

      await assertFails(inactiveAdminDb.collection('advisories').doc('ADV-INACTIVE-NEW').set(
        buildAdvisory({ id: 'ADV-INACTIVE-NEW' })
      ));
      await assertFails(inactiveAdminDb.collection('advisories').doc(advisory.id).update({ isActive: false }));
      await assertFails(inactiveAdminDb.collection('advisories').doc(advisory.id).delete());
    });
  });

  describe('Units Authorization (Phase 4D.3)', function() {

    function buildUnit(overrides = {}) {
      const now = new Date();
      return {
        id: overrides.id || 'UNIT-001',
        name: overrides.name || 'ICER Ambulance 1',
        type: overrides.type || 'Ambulance',
        agency: overrides.agency || 'ICER',
        status: overrides.status || 'Available',
        location: overrides.location || 'City Proper Station',
        assignedTo: overrides.assignedTo || 'None',
        crew: overrides.crew || '3 EMTs',
        iconCodePoint: overrides.iconCodePoint ?? 58000,
        iconFontFamily: overrides.iconFontFamily || 'MaterialIcons',
        iconFontPackage: overrides.iconFontPackage ?? null,
        colorValue: overrides.colorValue ?? 0xFFDC2626,
        createdAt: overrides.createdAt || now,
        updatedAt: overrides.updatedAt || now,
        createdBy: overrides.createdBy || 'disp-unit-001',
      };
    }

    async function seedUnit(unitData) {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('units').doc(unitData.id).set(unitData);
      });
    }

    it('allows active dispatcher, admin, and agency to get and list units', async function() {
      const unit = buildUnit({ id: 'UNIT-READ-001' });
      await seedUnit(unit);

      const dispDb = (await createAuthContext(testEnv, 'disp-unit-read', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const adminDb = (await createAuthContext(testEnv, 'admin-unit-read', {
        role: 'admin',
        isActive: true,
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-unit-read', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();

      for (const db of [dispDb, adminDb, agencyDb]) {
        const snap = await assertSucceeds(db.collection('units').doc(unit.id).get());
        assert.equal(snap.data().id, unit.id);
        const listSnap = await assertSucceeds(db.collection('units').get());
        assert.equal(listSnap.size, 1);
      }
    });

    it('denies unauthenticated user and citizen from getting or listing units', async function() {
      const unit = buildUnit({ id: 'UNIT-DENY-001' });
      await seedUnit(unit);
      await seedUser(buildUser({ uid: 'citizen-unit-001', role: 'citizen', isActive: true }));

      const unauthDb = createUnauthContext(testEnv).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-unit-001', {
        phone_number: '+639171234567',
      })).firestore();

      for (const db of [unauthDb, citizenDb]) {
        await assertFails(db.collection('units').doc(unit.id).get());
        await assertFails(db.collection('units').get());
      }
    });

    it('denies inactive staff and agency without agency claim from reading units', async function() {
      const unit = buildUnit({ id: 'UNIT-INACTIVE-001' });
      await seedUnit(unit);

      const inactiveDispDb = (await createAuthContext(testEnv, 'disp-unit-inactive', {
        role: 'dispatcher',
        isActive: false,
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-unit-inactive', {
        role: 'admin',
        isActive: false,
      })).firestore();
      const inactiveAgencyDb = (await createAuthContext(testEnv, 'agency-unit-inactive', {
        role: 'agency',
        agency: 'ICER',
        isActive: false,
      })).firestore();
      const agencyNoClaimDb = (await createAuthContext(testEnv, 'agency-unit-noclaim', {
        role: 'agency',
        isActive: true,
      })).firestore();

      for (const db of [inactiveDispDb, inactiveAdminDb, inactiveAgencyDb, agencyNoClaimDb]) {
        await assertFails(db.collection('units').doc(unit.id).get());
        await assertFails(db.collection('units').get());
      }
    });

    it('allows active dispatcher and active admin to create and update units', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-unit-write', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const adminDb = (await createAuthContext(testEnv, 'admin-unit-write', {
        role: 'admin',
        isActive: true,
      })).firestore();

      await assertSucceeds(dispDb.collection('units').doc('UNIT-DISP-001').set(
        buildUnit({ id: 'UNIT-DISP-001', createdBy: 'disp-unit-write' })
      ));
      await assertSucceeds(dispDb.collection('units').doc('UNIT-DISP-001').update({
        status: 'Dispatched',
        assignedTo: 'INC-001',
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
        updatedBy: 'disp-unit-write',
      }));

      await assertSucceeds(adminDb.collection('units').doc('UNIT-ADMIN-001').set(
        buildUnit({ id: 'UNIT-ADMIN-001', createdBy: 'admin-unit-write' })
      ));
      await assertSucceeds(adminDb.collection('units').doc('UNIT-ADMIN-001').update({
        status: 'Offline',
        updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
        updatedBy: 'admin-unit-write',
      }));
    });

    it('denies active agency, citizen, and unauthenticated user from creating or updating units', async function() {
      const unit = buildUnit({ id: 'UNIT-WRITE-DENY-001' });
      await seedUnit(unit);
      await seedUser(buildUser({ uid: 'citizen-unit-002', role: 'citizen', isActive: true }));

      const agencyDb = (await createAuthContext(testEnv, 'agency-unit-write', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-unit-002', {
        phone_number: '+639171234567',
      })).firestore();
      const unauthDb = createUnauthContext(testEnv).firestore();

      for (const db of [agencyDb, citizenDb, unauthDb]) {
        await assertFails(db.collection('units').doc('UNIT-NEW-DENY').set(
          buildUnit({ id: 'UNIT-NEW-DENY' })
        ));
        await assertFails(db.collection('units').doc(unit.id).update({ status: 'Offline' }));
      }
    });

    it('denies inactive dispatcher and inactive admin from creating or updating units', async function() {
      const unit = buildUnit({ id: 'UNIT-INACTIVE-WRITE-001' });
      await seedUnit(unit);

      const inactiveDispDb = (await createAuthContext(testEnv, 'disp-unit-inact-w', {
        role: 'dispatcher',
        isActive: false,
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-unit-inact-w', {
        role: 'admin',
        isActive: false,
      })).firestore();

      for (const db of [inactiveDispDb, inactiveAdminDb]) {
        await assertFails(db.collection('units').doc('UNIT-INACT-NEW').set(
          buildUnit({ id: 'UNIT-INACT-NEW' })
        ));
        await assertFails(db.collection('units').doc(unit.id).update({ status: 'Offline' }));
      }
    });

    it('allows active admin to delete units', async function() {
      const unit = buildUnit({ id: 'UNIT-DEL-001' });
      await seedUnit(unit);

      const adminDb = (await createAuthContext(testEnv, 'admin-unit-del', {
        role: 'admin',
        isActive: true,
      })).firestore();

      await assertSucceeds(adminDb.collection('units').doc(unit.id).delete());
    });

    it('denies active dispatcher, active agency, citizen, inactive admin, and unauthenticated user from deleting units', async function() {
      const unit = buildUnit({ id: 'UNIT-DEL-DENY-001' });
      await seedUnit(unit);
      await seedUser(buildUser({ uid: 'citizen-unit-003', role: 'citizen', isActive: true }));

      const dispDb = (await createAuthContext(testEnv, 'disp-unit-del', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-unit-del', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-unit-003', {
        phone_number: '+639171234567',
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-unit-del-inact', {
        role: 'admin',
        isActive: false,
      })).firestore();
      const unauthDb = createUnauthContext(testEnv).firestore();

      for (const db of [dispDb, agencyDb, citizenDb, inactiveAdminDb, unauthDb]) {
        await assertFails(db.collection('units').doc(unit.id).delete());
      }
    });
  });

  describe('Call Logs Authorization (Phase 4D.3)', function() {

    function buildCallLog(overrides = {}) {
      return {
        id: overrides.id || 'LOG-001',
        callerName: overrides.callerName || 'Maria Santos',
        callerPhone: overrides.callerPhone || '+639171234567',
        category: overrides.category || 'Medical',
        priority: overrides.priority || 'High',
        description: overrides.description || 'Caller reported chest pain near Jaro Plaza.',
        dispatcherId: overrides.dispatcherId || 'disp-log-001',
        dispatcherName: overrides.dispatcherName || 'Dispatcher One',
        createdAt: overrides.createdAt !== undefined
          ? overrides.createdAt
          : firebase.firestore.FieldValue.serverTimestamp(),
        incidentId: overrides.incidentId !== undefined ? overrides.incidentId : null,
      };
    }

    async function seedCallLog(logData) {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('call_logs').doc(logData.id).set(logData);
      });
    }

    it('allows active dispatcher and active admin to get and list call logs', async function() {
      const log = buildCallLog({ id: 'LOG-READ-001', createdAt: new Date() });
      await seedCallLog(log);

      const dispDb = (await createAuthContext(testEnv, 'disp-log-read', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const adminDb = (await createAuthContext(testEnv, 'admin-log-read', {
        role: 'admin',
        isActive: true,
      })).firestore();

      for (const db of [dispDb, adminDb]) {
        const snap = await assertSucceeds(db.collection('call_logs').doc(log.id).get());
        assert.equal(snap.data().id, log.id);
        const listSnap = await assertSucceeds(db.collection('call_logs').get());
        assert.equal(listSnap.size, 1);
      }
    });

    it('denies unauthenticated user, citizen, and active agency from getting or listing call logs', async function() {
      const log = buildCallLog({ id: 'LOG-DENY-001', createdAt: new Date() });
      await seedCallLog(log);
      await seedUser(buildUser({ uid: 'citizen-log-001', role: 'citizen', isActive: true }));

      const unauthDb = createUnauthContext(testEnv).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-log-001', {
        phone_number: '+639171234567',
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-log-read', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();

      for (const db of [unauthDb, citizenDb, agencyDb]) {
        await assertFails(db.collection('call_logs').doc(log.id).get());
        await assertFails(db.collection('call_logs').get());
      }
    });

    it('denies inactive dispatcher and inactive admin from getting or listing call logs', async function() {
      const log = buildCallLog({ id: 'LOG-INACT-001', createdAt: new Date() });
      await seedCallLog(log);

      const inactiveDispDb = (await createAuthContext(testEnv, 'disp-log-inact', {
        role: 'dispatcher',
        isActive: false,
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-log-inact', {
        role: 'admin',
        isActive: false,
      })).firestore();

      for (const db of [inactiveDispDb, inactiveAdminDb]) {
        await assertFails(db.collection('call_logs').doc(log.id).get());
        await assertFails(db.collection('call_logs').get());
      }
    });

    it('allows active dispatcher and active admin to create valid call log with allowlisted fields and server timestamp', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-create', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const adminDb = (await createAuthContext(testEnv, 'admin-log-create', {
        role: 'admin',
        isActive: true,
      })).firestore();

      await assertSucceeds(dispDb.collection('call_logs').doc('LOG-DISP-001').set(
        buildCallLog({
          id: 'LOG-DISP-001',
          dispatcherId: 'disp-log-create',
          incidentId: null,
        })
      ));

      await assertSucceeds(adminDb.collection('call_logs').doc('LOG-ADMIN-001').set(
        buildCallLog({
          id: 'LOG-ADMIN-001',
          dispatcherId: 'admin-log-create',
          dispatcherName: 'Admin One',
          incidentId: 'INC-001',
        })
      ));
    });

    it('denies active dispatcher from creating call log with extra unallowlisted fields (BUG-009 regression)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-extra', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      const payload = {
        ...buildCallLog({ id: 'LOG-DISP-EXTRA', dispatcherId: 'disp-log-extra' }),
        injectedField: 'unexpected',
      };

      await assertFails(dispDb.collection('call_logs').doc('LOG-DISP-EXTRA').set(payload));
    });

    it('denies active dispatcher from creating call log with client-supplied createdAt timestamp (BUG-009 regression)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-time', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      const payload = buildCallLog({
        id: 'LOG-DISP-TIME',
        dispatcherId: 'disp-log-time',
        createdAt: new Date(Date.now() - 60000),
      });

      await assertFails(dispDb.collection('call_logs').doc('LOG-DISP-TIME').set(payload));
    });

    it('denies active admin from creating call log with extra fields or client-supplied createdAt timestamp', async function() {
      const adminDb = (await createAuthContext(testEnv, 'admin-log-invalid', {
        role: 'admin',
        isActive: true,
      })).firestore();

      await assertFails(adminDb.collection('call_logs').doc('LOG-ADMIN-EXTRA').set({
        ...buildCallLog({ id: 'LOG-ADMIN-EXTRA', dispatcherId: 'admin-log-invalid' }),
        extra: true,
      }));

      await assertFails(adminDb.collection('call_logs').doc('LOG-ADMIN-TIME').set(
        buildCallLog({
          id: 'LOG-ADMIN-TIME',
          dispatcherId: 'admin-log-invalid',
          createdAt: new Date(Date.now() - 60000),
        })
      ));
    });

    it('denies unauthenticated user, citizen, active agency, and inactive staff from creating call logs', async function() {
      await seedUser(buildUser({ uid: 'citizen-log-002', role: 'citizen', isActive: true }));

      const unauthDb = createUnauthContext(testEnv).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-log-002', {
        phone_number: '+639171234567',
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-log-create', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();
      const inactiveDispDb = (await createAuthContext(testEnv, 'disp-log-inact-c', {
        role: 'dispatcher',
        isActive: false,
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-log-inact-c', {
        role: 'admin',
        isActive: false,
      })).firestore();

      for (const db of [unauthDb, citizenDb, agencyDb, inactiveDispDb, inactiveAdminDb]) {
        await assertFails(db.collection('call_logs').doc('LOG-DENY-NEW').set(
          buildCallLog({ id: 'LOG-DENY-NEW' })
        ));
      }
    });

    it('denies dispatcher or admin from spoofing another dispatcherId (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-spoof', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const adminDb = (await createAuthContext(testEnv, 'admin-log-spoof', {
        role: 'admin',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('call_logs').doc('LOG-SPOOF-1').set(
        buildCallLog({ id: 'LOG-SPOOF-1', dispatcherId: 'other-dispatcher-uid' })
      ));
      await assertFails(adminDb.collection('call_logs').doc('LOG-SPOOF-2').set(
        buildCallLog({ id: 'LOG-SPOOF-2', dispatcherId: 'other-admin-uid' })
      ));
    });

    it('denies call log creation when required fields are missing (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-missing', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      const missingCaller = buildCallLog({ id: 'LOG-MISS-1', dispatcherId: 'disp-log-missing' });
      delete missingCaller.callerName;
      await assertFails(dispDb.collection('call_logs').doc('LOG-MISS-1').set(missingCaller));

      const missingIncidentKey = buildCallLog({ id: 'LOG-MISS-2', dispatcherId: 'disp-log-missing' });
      delete missingIncidentKey.incidentId;
      await assertFails(dispDb.collection('call_logs').doc('LOG-MISS-2').set(missingIncidentKey));
    });

    it('denies call log creation with blank or whitespace-only required strings (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-blank', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('call_logs').doc('LOG-BLANK-1').set(
        buildCallLog({ id: 'LOG-BLANK-1', dispatcherId: 'disp-log-blank', callerName: '   ' })
      ));
      await assertFails(dispDb.collection('call_logs').doc('LOG-BLANK-2').set(
        { ...buildCallLog({ id: 'LOG-BLANK-2', dispatcherId: 'disp-log-blank' }), description: '' }
      ));
      await assertFails(dispDb.collection('call_logs').doc('LOG-BLANK-3').set(
        buildCallLog({ id: 'LOG-BLANK-3', dispatcherId: 'disp-log-blank', dispatcherName: '  ' })
      ));
    });

    it('denies call log creation with oversized string fields (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-size', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('call_logs').doc('LOG-SIZE-1').set(
        buildCallLog({ id: 'LOG-SIZE-1', dispatcherId: 'disp-log-size', callerName: 'A'.repeat(121) })
      ));
      await assertFails(dispDb.collection('call_logs').doc('LOG-SIZE-2').set(
        buildCallLog({ id: 'LOG-SIZE-2', dispatcherId: 'disp-log-size', description: 'D'.repeat(1001) })
      ));
    });

    it('denies call log creation with mismatched document id (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-docid', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('call_logs').doc('LOG-DOC-A').set(
        buildCallLog({ id: 'LOG-DOC-B', dispatcherId: 'disp-log-docid' })
      ));
    });

    it('denies call log creation with invalid optional incidentId (DISP-03)', async function() {
      const dispDb = (await createAuthContext(testEnv, 'disp-log-incid', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();

      await assertFails(dispDb.collection('call_logs').doc('LOG-INC-1').set(
        buildCallLog({ id: 'LOG-INC-1', dispatcherId: 'disp-log-incid', incidentId: '   ' })
      ));
      await assertFails(dispDb.collection('call_logs').doc('LOG-INC-2').set(
        buildCallLog({ id: 'LOG-INC-2', dispatcherId: 'disp-log-incid', incidentId: 12345 })
      ));
      await assertFails(dispDb.collection('call_logs').doc('LOG-INC-3').set(
        buildCallLog({ id: 'LOG-INC-3', dispatcherId: 'disp-log-incid', incidentId: 'I'.repeat(121) })
      ));
    });
    it('allows only active admin to update and delete call logs', async function() {
      const log = buildCallLog({ id: 'LOG-MUT-001', createdAt: new Date() });
      await seedCallLog(log);
      await seedUser(buildUser({ uid: 'citizen-log-003', role: 'citizen', isActive: true }));

      const dispDb = (await createAuthContext(testEnv, 'disp-log-mut', {
        role: 'dispatcher',
        isActive: true,
      })).firestore();
      const agencyDb = (await createAuthContext(testEnv, 'agency-log-mut', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      })).firestore();
      const citizenDb = (await createAuthContext(testEnv, 'citizen-log-003', {
        phone_number: '+639171234567',
      })).firestore();
      const inactiveAdminDb = (await createAuthContext(testEnv, 'admin-log-mut-inact', {
        role: 'admin',
        isActive: false,
      })).firestore();
      const unauthDb = createUnauthContext(testEnv).firestore();

      for (const db of [dispDb, agencyDb, citizenDb, inactiveAdminDb, unauthDb]) {
        await assertFails(db.collection('call_logs').doc(log.id).update({ priority: 'Standard' }));
        await assertFails(db.collection('call_logs').doc(log.id).delete());
      }

      const adminDb = (await createAuthContext(testEnv, 'admin-log-mut', {
        role: 'admin',
        isActive: true,
      })).firestore();
      await assertSucceeds(adminDb.collection('call_logs').doc(log.id).update({
        priority: 'Standard',
        incidentId: 'INC-999',
      }));
      await assertSucceeds(adminDb.collection('call_logs').doc(log.id).delete());
    });
  });
});
