const { assert } = require('chai');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const PROJECT_ID = 'demo-sugid';

function createAuthContext(env, uid, claims = {}) {
  return env.authenticatedContext(uid, claims);
}

function createUnauthContext(env) {
  return env.unauthenticatedContext();
}

function createTestFile(content = 'fake-image-data', contentType = 'image/jpeg') {
  return new Blob([content], { type: contentType });
}

describe('Storage Security Rules', function() {
  this.timeout(30000);

  let testEnv;
  let storage;

  before(async function() {
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        host: '127.0.0.1',
        port: 8080,
      },
      storage: {
        rules: require('fs').readFileSync(
          require('path').resolve(__dirname, '../../storage.rules'),
          'utf8'
        ),
        host: '127.0.0.1',
        port: 9199,
      },
    });

    await testEnv.clearStorage();
  });

  after(async function() {
    await testEnv.cleanup();
  });

  async function seedCitizenUser(uid, overrides = {}) {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await context.firestore().collection('users').doc(uid).set({
        uid,
        email: `${uid}@example.com`,
        fullName: 'Test Citizen',
        barangay: 'City Proper - Calle Real',
        role: 'citizen',
        isActive: true,
        createdAt: new Date(),
        ...overrides,
      });
    });
  }

  beforeEach(async function() {
    await testEnv.clearStorage();
    await testEnv.clearFirestore();
    storage = testEnv.unauthenticatedContext().storage();
  });

  describe('Citizen Photo Upload', function() {

    beforeEach(async function() {
      await seedCitizenUser('citizen-123');
    });

    it('allows citizen to upload to own UID path for incident', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('denies citizen from uploading with another user UID prefix', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-456_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies citizen upload with invalid content type', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile('not-an-image', 'application/pdf');
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies citizen oversized upload (>5MB)', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const largeContent = 'x'.repeat(6 * 1024 * 1024);
      const file = new Blob([largeContent], { type: 'image/jpeg' });
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies citizen upload to path not under incident_photos', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`other_path/citizen-123_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('allows citizen to delete own photo', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
      await assertSucceeds(ref.delete());
    });

    it('denies citizen from deleting another user photo', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-456_1234567890.jpg`);

      await assertFails(ref.delete());
    });

    it('allows citizen to read own photo', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
      await assertSucceeds(ref.getDownloadURL());
    });

    it('denies citizen from reading another user photo', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', {
        role: 'citizen',
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-456_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });
  });

  describe('Realistic Citizen Photo Upload (BUG-001 Regression)', function() {

    it('allows realistic citizen without role claim to upload to own UID path (BUG-001)', async function() {
      const uid = 'citizen-real-001';
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('users').doc(uid).set({
          uid,
          email: 'citizen@example.com',
          fullName: 'Real Citizen',
          barangay: 'City Proper - Calle Real',
          role: 'citizen',
          isActive: true,
          createdAt: new Date(),
        });
      });

      const ctx = await createAuthContext(testEnv, uid, {
        email: 'citizen@example.com',
        email_verified: true,
      });

      const file = createTestFile('valid-jpeg-bytes', 'image/jpeg');
      const ref = ctx.storage().ref(`incident_photos/INC-BUG001/${uid}_1700000000000.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('denies realistic citizen without role claim from uploading to another citizen path', async function() {
      const uid = 'citizen-real-001';
      const ctx = await createAuthContext(testEnv, uid, {
        email: 'citizen@example.com',
        email_verified: true,
      });

      const file = createTestFile('valid-jpeg-bytes', 'image/jpeg');
      const ref = ctx.storage().ref(`incident_photos/INC-BUG001/citizen-other-002_1700000000000.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies unauthenticated user from uploading to citizen incident photo path', async function() {
      const ctx = createUnauthContext(testEnv);
      const file = createTestFile('valid-jpeg-bytes', 'image/jpeg');
      const ref = ctx.storage().ref(`incident_photos/INC-BUG001/citizen-real-001_1700000000000.jpg`);

      await assertFails(ref.put(file));
    });

    it('allows realistic citizen without role claim to read and delete own uploaded photo', async function() {
      const uid = 'citizen-real-001';
      await seedCitizenUser(uid, { email: 'citizen@example.com' });

      const ctx = await createAuthContext(testEnv, uid, {
        email: 'citizen@example.com',
        email_verified: true,
      });

      const file = createTestFile('valid-jpeg-bytes', 'image/jpeg');
      const ref = ctx.storage().ref(`incident_photos/INC-BUG001/${uid}_1700000000000.jpg`);

      await assertSucceeds(ref.put(file));
      await assertSucceeds(ref.getDownloadURL());
      await assertSucceeds(ref.delete());
    });

    it('denies authenticated user without Firestore citizen profile from uploading, reading, or deleting', async function() {
      const uid = 'no-profile-user';
      await seedCitizenUser(uid, { email: 'noprofile@example.com' });
      const ctx = await createAuthContext(testEnv, uid, {
        email: 'noprofile@example.com',
        email_verified: true,
      });
      const existingRef = ctx.storage().ref(`incident_photos/INC-NOPROF/${uid}_1700000000000.jpg`);
      await assertSucceeds(existingRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));

      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('users').doc(uid).delete();
      });

      const newRef = ctx.storage().ref(`incident_photos/INC-NOPROF/${uid}_1700000000001.jpg`);
      await assertFails(newRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));
      await assertFails(existingRef.getDownloadURL());
      await assertFails(existingRef.delete());
    });

    it('denies inactive citizen (isActive: false) from uploading, reading, or deleting', async function() {
      const uid = 'citizen-inactive-001';
      await seedCitizenUser(uid, { email: 'inactive@example.com', isActive: true });

      const ctx = await createAuthContext(testEnv, uid, {
        email: 'inactive@example.com',
        email_verified: true,
      });
      const existingRef = ctx.storage().ref(`incident_photos/INC-INACT/${uid}_1700000000000.jpg`);
      await assertSucceeds(existingRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));

      await seedCitizenUser(uid, { email: 'inactive@example.com', isActive: false });

      const newRef = ctx.storage().ref(`incident_photos/INC-INACT/${uid}_1700000000001.jpg`);
      await assertFails(newRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));
      await assertFails(existingRef.getDownloadURL());
      await assertFails(existingRef.delete());
    });

    it('denies citizen from uploading into another citizen existing incident', async function() {
      const uid = 'citizen-real-002';
      await seedCitizenUser(uid, { email: 'citizen2@example.com' });
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('incidents').doc('INC-EXISTING').set({
          id: 'INC-EXISTING',
          reporterId: 'citizen-real-001',
          status: 'Pending',
        });
      });

      const ctx = await createAuthContext(testEnv, uid, {
        email: 'citizen2@example.com',
        email_verified: true,
      });

      const file = createTestFile('valid-jpeg-bytes', 'image/jpeg');
      const ref = ctx.storage().ref(`incident_photos/INC-EXISTING/${uid}_1700000000000.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies citizen from reading or deleting another citizen existing incident photo', async function() {
      const ownerUid = 'citizen-real-001';
      const otherUid = 'citizen-real-002';
      await seedCitizenUser(ownerUid, { email: 'citizen@example.com' });
      await seedCitizenUser(otherUid, { email: 'citizen2@example.com' });

      const ownerCtx = await createAuthContext(testEnv, ownerUid, {
        email: 'citizen@example.com',
        email_verified: true,
      });
      const ownerRef = ownerCtx.storage().ref(`incident_photos/INC-EXISTING/${ownerUid}_1700000000000.jpg`);
      await assertSucceeds(ownerRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));

      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('incidents').doc('INC-EXISTING').set({
          id: 'INC-EXISTING',
          reporterId: ownerUid,
          status: 'Pending',
        });
      });

      const otherCtx = await createAuthContext(testEnv, otherUid, {
        email: 'citizen2@example.com',
        email_verified: true,
      });
      const otherRef = otherCtx.storage().ref(`incident_photos/INC-EXISTING/${ownerUid}_1700000000000.jpg`);

      await assertFails(otherRef.getDownloadURL());
      await assertFails(otherRef.delete());
    });

    it('denies citizen from reading or deleting own UID-prefixed photo inside another citizen incident', async function() {
      const ownerUid = 'citizen-real-001';
      const otherUid = 'citizen-real-002';
      await seedCitizenUser(otherUid, { email: 'citizen2@example.com' });

      const otherCtx = await createAuthContext(testEnv, otherUid, {
        email: 'citizen2@example.com',
        email_verified: true,
      });
      const otherRef = otherCtx.storage().ref(`incident_photos/INC-OTHER/${otherUid}_1700000000000.jpg`);
      await assertSucceeds(otherRef.put(createTestFile('valid-jpeg-bytes', 'image/jpeg')));

      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('incidents').doc('INC-OTHER').set({
          id: 'INC-OTHER',
          reporterId: ownerUid,
          status: 'Pending',
        });
      });

      await assertFails(otherRef.getDownloadURL());
      await assertFails(otherRef.delete());
    });

    it('allows active citizen to read own submitted photo, but denies deleting or overwriting submitted evidence', async function() {
      const uid = 'citizen-real-001';
      await seedCitizenUser(uid, { email: 'citizen@example.com' });

      const ctx = await createAuthContext(testEnv, uid, {
        email: 'citizen@example.com',
        email_verified: true,
      });
      const submittedRef = ctx.storage().ref(`incident_photos/INC-SUBMITTED/${uid}_1700000000000.jpg`);
      await assertSucceeds(submittedRef.put(createTestFile('evidence-bytes', 'image/jpeg')));

      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('incidents').doc('INC-SUBMITTED').set({
          id: 'INC-SUBMITTED',
          reporterId: uid,
          status: 'Pending',
        });
      });

      await assertSucceeds(submittedRef.getDownloadURL());

      await assertFails(submittedRef.delete());
      await assertFails(submittedRef.put(createTestFile('tampered-bytes', 'image/jpeg')));
      const extraRef = ctx.storage().ref(`incident_photos/INC-SUBMITTED/${uid}_1700000000001.jpg`);
      await assertFails(extraRef.put(createTestFile('extra-bytes', 'image/jpeg')));
    });
  });

  describe('Dispatcher and Admin Photo Access', function() {

    it('allows dispatcher to read any incident photo', async function() {
      const ctx = await createAuthContext(testEnv, 'dispatcher-001', {
        role: 'dispatcher',
        isActive: true,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.getDownloadURL());
    });

    it('allows admin to read any incident photo', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-001', {
        role: 'admin',
        isActive: true,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.getDownloadURL());
    });

    it('allows dispatcher to upload photo for any incident', async function() {
      const ctx = await createAuthContext(testEnv, 'dispatcher-001', {
        role: 'dispatcher',
        isActive: true,
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/dispatcher-001_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('allows admin to upload photo for any incident', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-001', {
        role: 'admin',
        isActive: true,
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/admin-001_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('denies dispatcher with isActive: false from reading photos', async function() {
      const ctx = await createAuthContext(testEnv, 'dispatcher-inactive', {
        role: 'dispatcher',
        isActive: false,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });

    it('denies admin with isActive: false from reading photos', async function() {
      const ctx = await createAuthContext(testEnv, 'admin-inactive', {
        role: 'admin',
        isActive: false,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });

    it('denies dispatcher with missing isActive claim from reading photos', async function() {
      const ctx = await createAuthContext(testEnv, 'dispatcher-noactive', {
        role: 'dispatcher',
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });
  });

  describe('Agency Photo Access', function() {

    beforeEach(async function() {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('incidents').doc('INC-001').set({
          id: 'INC-001',
          assignedAgency: 'ICER',
          status: 'Dispatched',
          reporterId: 'citizen-123',
          category: 'Fire',
          description: 'Test incident',
          latitude: 10.7202,
          longitude: 122.5621,
          locationIsKnown: true,
          address: 'Test Address',
          barangay: 'City Proper - Calle Real',
          city: 'Iloilo City',
          priority: 'High',
          statusHistory: [{
            status: 'Pending',
            changedById: 'citizen-123',
            changedByName: 'Test Citizen',
            timestamp: new Date(),
            note: 'Incident report submitted.',
          }],
          coReporters: [],
          createdAt: new Date(),
          updatedAt: new Date(),
        });
      });
    });

    it('allows agency to read photo for assigned incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertSucceeds(ref.getDownloadURL());
    });

    it('denies agency from reading photo for another agency incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-bfp', {
        role: 'agency',
        agency: 'BFP',
        isActive: true,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });

    it('allows agency to upload photo for assigned incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-icer', {
        role: 'agency',
        agency: 'ICER',
        isActive: true,
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/agency-icer_1234567890.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('denies agency from uploading to another agency incident', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-bfp', {
        role: 'agency',
        agency: 'BFP',
        isActive: true,
      });

      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/agency-bfp_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies agency with isActive: false from reading assigned photos', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-inactive', {
        role: 'agency',
        agency: 'ICER',
        isActive: false,
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });

    it('denies agency with missing isActive claim from reading assigned photos', async function() {
      const ctx = await createAuthContext(testEnv, 'agency-noactive', {
        role: 'agency',
        agency: 'ICER',
      });

      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });
  });

  describe('Unauthenticated Access', function() {

    it('denies unauthenticated read', async function() {
      const ctx = createUnauthContext(testEnv);
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.getDownloadURL());
    });

    it('denies unauthenticated write', async function() {
      const ctx = createUnauthContext(testEnv);
      const file = createTestFile();
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.put(file));
    });

    it('denies unauthenticated delete', async function() {
      const ctx = createUnauthContext(testEnv);
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_1234567890.jpg`);

      await assertFails(ref.delete());
    });

    it('denies access to other paths', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', { role: 'citizen' });
      const ref = ctx.storage().ref(`other_bucket_path/file.jpg`);

      await assertFails(ref.getDownloadURL());
      await assertFails(ref.put(createTestFile()));
    });
  });

  describe('Content Type and Size Validation', function() {

    beforeEach(async function() {
      await seedCitizenUser('citizen-123');
    });

    const validTypes = ['image/jpeg', 'image/png', 'image/webp'];
    const invalidTypes = ['application/pdf', 'text/plain', 'video/mp4', 'application/octet-stream'];

    validTypes.forEach(type => {
      it(`allows valid content type: ${type}`, async function() {
        const ctx = await createAuthContext(testEnv, 'citizen-123', { role: 'citizen' });
        const file = createTestFile('test', type);
        const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_${Date.now()}.jpg`);

        await assertSucceeds(ref.put(file));
      });
    });

    invalidTypes.forEach(type => {
      it(`denies invalid content type: ${type}`, async function() {
        const ctx = await createAuthContext(testEnv, 'citizen-123', { role: 'citizen' });
        const file = createTestFile('test', type);
        const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_${Date.now()}.jpg`);

        await assertFails(ref.put(file));
      });
    });

    it('allows upload at exactly 5MB limit', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', { role: 'citizen' });

      await testEnv.withSecurityRulesDisabled(async (context) => {
        await context.firestore().collection('users').doc('citizen-123').set({
          uid: 'citizen-123',
          role: 'citizen',
          isActive: true,
          phoneNumber: '+639171234567',
          fullName: 'Test Citizen',
          barangay: 'City Proper - Calle Real',
          createdAt: new Date(),
        });
      });

      const content = 'x'.repeat(5 * 1024 * 1024 - 1);
      const file = new Blob([content], { type: 'image/jpeg' });
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_${Date.now()}.jpg`);

      await assertSucceeds(ref.put(file));
    });

    it('denies upload over 5MB limit', async function() {
      const ctx = await createAuthContext(testEnv, 'citizen-123', { role: 'citizen' });
      const content = 'x'.repeat(5 * 1024 * 1024 + 1);
      const file = new Blob([content], { type: 'image/jpeg' });
      const ref = ctx.storage().ref(`incident_photos/INC-001/citizen-123_${Date.now()}.jpg`);

      await assertFails(ref.put(file));
    });
  });
});