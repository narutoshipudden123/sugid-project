try {
  window.localStorage.removeItem('sugid_offline_reports');
} catch (error) {
  console.warn('[SUGID Storage] Could not clear the legacy incident cache.');
}

window.sugidBridge = {
  playEmergencyTone: function(type = 'alarm') {
    try {
      const AudioContext = window.AudioContext || window.webkitAudioContext;
      if (!AudioContext) return;
      const ctx = new AudioContext();

      if (type === 'alarm') {
        const now = ctx.currentTime;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();

        osc.type = 'sawtooth';
        osc.frequency.setValueAtTime(650, now);
        osc.frequency.linearRampToValueAtTime(900, now + 0.25);
        osc.frequency.linearRampToValueAtTime(650, now + 0.5);
        osc.frequency.linearRampToValueAtTime(900, now + 0.75);

        gain.gain.setValueAtTime(0.15, now);
        gain.gain.exponentialRampToValueAtTime(0.001, now + 1.0);

        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + 1.0);
      } else if (type === 'success') {
        const now = ctx.currentTime;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();

        osc.type = 'sine';
        osc.frequency.setValueAtTime(523.25, now);
        osc.frequency.setValueAtTime(659.25, now + 0.15);
        osc.frequency.setValueAtTime(783.99, now + 0.3);

        gain.gain.setValueAtTime(0.2, now);
        gain.gain.exponentialRampToValueAtTime(0.001, now + 0.6);

        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + 0.6);
      }
    } catch (e) {
      console.warn('[SUGID Audio] Could not play emergency audio:', e);
    }
  },

  callEmergencyNumber: function(phoneNumber) {
    console.log('[SUGID Emergency] Dialing:', phoneNumber);
    if (!phoneNumber) return;
    let target = phoneNumber;
    if (target.includes('/')) {
      target = target.split('/')[0].trim();
    } else if (target.includes(',')) {
      target = target.split(',')[0].trim();
    }
    if (navigator.vibrate) {
      try {
        navigator.vibrate([200, 100, 200, 100, 400]);
      } catch (e) {}
    }
    this.playEmergencyTone('alarm');

    const cleanNumber = target.replace(/[^0-9+]/g, '');
    window.location.href = 'tel:' + cleanNumber;
  },

  getAccurateGps: function(callback) {
    if (!navigator.geolocation) {
      console.warn('[SUGID Geo] Geolocation not supported, using Iloilo City default');
      if (callback) callback({ lat: 10.7202, lng: 122.5621, accuracy: 50 });
      return;
    }

    navigator.geolocation.getCurrentPosition(
      (position) => {
        const coords = {
          lat: position.coords.latitude,
          lng: position.coords.longitude,
          accuracy: position.coords.accuracy,
        };
        console.log('[SUGID Geo] Real GPS acquired:', coords);
        if (callback) callback(coords);
      },
      (error) => {
        console.warn('[SUGID Geo] Geolocation error or denied:', error.message);
        if (callback) callback({ lat: 10.7202, lng: 122.5621, accuracy: 100 });
      },
      {
        enableHighAccuracy: true,
        timeout: 10000,
        maximumAge: 0,
      }
    );
  },

  requestNotificationPermission: function() {
    if ('Notification' in window && Notification.permission !== 'granted') {
      Notification.requestPermission().then((permission) => {
        console.log('[SUGID Notification] Permission status:', permission);
      });
    }
  },

  showEmergencyNotification: function(title, body) {
    if ('Notification' in window && Notification.permission === 'granted') {
      new Notification(title, {
        body: body,
        icon: '/icons/Icon-192.png',
        badge: '/icons/Icon-192.png',
      });
    }
  },

  openGoogleMaps: function(lat, lng) {
    const url = `https://www.google.com/maps?q=${lat},${lng}&z=16`;
    window.open(url, '_blank');
  },

  syncChannel: (typeof BroadcastChannel !== 'undefined') ? new BroadcastChannel('sugid_realtime_sync') : null,
  syncListeners: [],

  broadcastIncidentEvent: function(eventType, incidentData) {
    try {
      const packet = { type: eventType, data: incidentData, timestamp: Date.now() };
      if (this.syncChannel) {
        this.syncChannel.postMessage(packet);
      }
      localStorage.setItem('sugid_realtime_incident_event', JSON.stringify(packet));
      console.log('[SUGID Realtime] Broadcasted event:', eventType, incidentData ? incidentData.id : '');
    } catch (e) {
      console.warn('[SUGID Realtime] Broadcast error:', e);
    }
  },

  registerSyncListener: function(callback) {
    if (typeof callback === 'function') {
      this.syncListeners.push(callback);
    }
    if (this.syncChannel && !this._channelBound) {
      this._channelBound = true;
      this.syncChannel.onmessage = (event) => {
        if (event && event.data) {
          console.log('[SUGID Realtime] Received cross-tab sync event:', event.data.type);
          this.syncListeners.forEach(cb => {
            try { cb(event.data); } catch (_) {}
          });
        }
      };
      window.addEventListener('storage', (e) => {
        if (e.key === 'sugid_realtime_incident_event' && e.newValue) {
          try {
            const parsed = JSON.parse(e.newValue);
            this.syncListeners.forEach(cb => {
              try { cb(parsed); } catch (_) {}
            });
          } catch (_) {}
        }
      });
    }
  },

  pickPhotoEvidence: function(maxSizeBytes = 5242880) {
    return new Promise((resolve) => {
      const input = document.createElement('input');
      input.type = 'file';
      input.accept = 'image/jpeg,image/png,image/webp,image/jpg';
      input.style.display = 'none';
      document.body.appendChild(input);

      input.onchange = function(e) {
        const file = e.target.files && e.target.files[0];
        try {
          if (input.parentNode) document.body.removeChild(input);
        } catch (_) {}

        if (!file) {
          resolve(JSON.stringify({ cancelled: true }));
          return;
        }

        const MAX_SIZE = Number(maxSizeBytes) || (5 * 1024 * 1024);
        const sizeMb = (file.size / (1024 * 1024)).toFixed(2);

        if (file.size > MAX_SIZE) {
          console.warn(`[SUGID Security] Photo evidence blocked: ${sizeMb} MB exceeds the 5 MB limit.`);
          resolve(JSON.stringify({
            success: false,
            sizeExceeded: true,
            error: `Security Alert: Selected file (${sizeMb} MB) exceeds the maximum allowed 5 MB photo evidence limit.`,
            fileSize: file.size,
            fileSizeMb: sizeMb,
            fileName: file.name
          }));
          return;
        }

        const validTypes = ['image/jpeg', 'image/png', 'image/webp', 'image/jpg'];
        if (file.type && !validTypes.includes(file.type.toLowerCase())) {
          resolve(JSON.stringify({
            success: false,
            error: 'Security Policy: Invalid file format. Only JPEG, PNG, and WEBP image files are allowed.'
          }));
          return;
        }

        const reader = new FileReader();
        reader.onload = function(evt) {
          resolve(JSON.stringify({
            success: true,
            dataUrl: evt.target.result,
            fileName: file.name,
            fileSize: file.size,
            fileSizeMb: sizeMb
          }));
        };
        reader.onerror = function() {
          resolve(JSON.stringify({
            success: false,
            error: 'Failed to read photo file from device.'
          }));
        };
        reader.readAsDataURL(file);
      };

      input.click();
    });
  }
};

console.log('[SUGID Bridge] Native JavaScript logic engine initialized.');
