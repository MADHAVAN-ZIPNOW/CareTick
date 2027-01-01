  /**
  * CareTick relay: sends chart photos to Team Pulse, which reads them with the shared
  * Claude account, and keeps the checked marks until the script in the WPS sheet
  * collects them. No paid API key and no Google Sheet are needed.
  *
  * Setup at script.google.com: in Project Settings > Script properties add
  *   POOL_APP_KEY  CareTick's key, the same one listed in Team Pulse's POOL_APPS
  *   ACCESS_CODE   a long secret word; the same one goes into CareTick and WPS
  * Then run testSetup once, and deploy as a Web app.
  */

  var TEAMPULSE_URL = 'https://team-pulse-mj1g.onrender.com';
  var STATUSES = ['complete', 'incomplete', 'doctor_sign', 'na', 'unclear'];

  function doPost(e) {
    try {
      var body = JSON.parse(e.postData.contents);
      var code = property_('ACCESS_CODE');
      if (body.accessCode !== code) throw new Error('Wrong access code.');
      if (body.action === 'scan') return reply_(scan_(body));
      if (body.action === 'page') return reply_(page_(body));
      if (body.action === 'chat') return reply_(chat_(body));
      if (body.action === 'write') return reply_(write_(body));
      if (body.action === 'pull') return reply_(pull_());
      if (body.action === 'done') return reply_(done_(body));
      throw new Error('Unknown request.');
    } catch (err) {
      return reply_({ ok: false, error: String((err && err.message) || err) });
    }
  }

  /** Run once from the editor: gives permission and checks the key. No photo is sent. */
  function testSetup() {
    property_('ACCESS_CODE');
    var status = callTeamPulse_({}).getResponseCode();
    // An empty request is refused as incomplete (422) only after the key is accepted.
    if (status !== 422) {
      throw new Error('Team Pulse answered ' + status + '. Check POOL_APP_KEY and that Team Pulse is deployed.');
    }
    Logger.log('Team Pulse accepts the key.');
  }

  function callTeamPulse_(payload, path) {
    return UrlFetchApp.fetch(TEAMPULSE_URL + '/api/pool/' + (path || 'scan'), {
      method: 'post',
      contentType: 'application/json',
      muteHttpExceptions: true,
      headers: { 'X-App-Key': property_('POOL_APP_KEY') },
      payload: JSON.stringify(payload),
    });
  }

  function reply_(data) {
    return ContentService.createTextOutput(JSON.stringify(data)).setMimeType(
      ContentService.MimeType.JSON
    );
  }

  function property_(name) {
    var value = PropertiesService.getScriptProperties().getProperty(name);
    if (!value) throw new Error('Script property ' + name + ' is not set.');
    return value.trim();
  }

  function scan_(body) {
    if (!body.image || !body.documents || !body.documents.length) {
      throw new Error('The photo did not arrive.');
    }
    var response = callTeamPulse_({
      image: body.image,
      mimeType: body.mimeType || 'image/jpeg',
      documents: body.documents,
    });
    var status = response.getResponseCode();
    var result;
    try {
      result = JSON.parse(response.getContentText());
    } catch (err) {
      throw new Error('Team Pulse is not ready (' + status + '). Please try again in a minute.');
    }
    if (status !== 200 || !result.ok) {
      var detail = typeof result.detail === 'string' ? ': ' + result.detail : '';
      throw new Error('The photo could not be read (' + status + ')' + detail);
    }
    return result;
  }

  /** Reads one photographed page of a patient file. */
  function page_(body) {
    if (!body.image || !body.forms || !body.forms.length) {
      throw new Error('The photo did not arrive.');
    }
    var response = callTeamPulse_(
      { image: body.image, mimeType: body.mimeType || 'image/jpeg', forms: body.forms },
      'page'
    );
    var status = response.getResponseCode();
    var result;
    try {
      result = JSON.parse(response.getContentText());
    } catch (err) {
      throw new Error('Team Pulse is not ready (' + status + '). Please try again in a minute.');
    }
    if (status !== 200 || !result.ok) {
      var detail = typeof result.detail === 'string' ? ': ' + result.detail : '';
      throw new Error('The page could not be read (' + status + ')' + detail);
    }
    return result;
  }

  /** Answers a question from the app's saved entries and from the web. */
  function chat_(body) {
    var response = callTeamPulse_(
      { question: body.question, name: body.name || '', activity: body.activity || '', history: body.history || [] },
      'chat'
    );
    var status = response.getResponseCode();
    var result;
    try {
      result = JSON.parse(response.getContentText());
    } catch (err) {
      throw new Error('Team Pulse is not ready (' + status + '). Please try again in a minute.');
    }
    if (status !== 200 || !result.ok) {
      var detail = typeof result.detail === 'string' ? ': ' + result.detail : '';
      throw new Error('No answer (' + status + ')' + detail);
    }
    return result;
  }

  /** Keeps one entry per room and date; saving again replaces it. */
  function write_(body) {
    var room = String(body.room || '').trim();
    if (!room) throw new Error('Enter the room number.');
    if (!/^\d{4}-\d{2}-\d{2}$/.test(body.date)) throw new Error('The date is not valid.');
    var rows = body.rows || [];
    if (!rows.length) throw new Error('There are no marks to save.');
    rows.forEach(function (row) {
      if (row.status === 'unclear' || STATUSES.indexOf(row.status) < 0) {
        throw new Error('Please check "' + row.name + '" first.');
      }
    });
    var key = 'entry ' + body.date + ' ' + room;
    var entry = { key: key, stamp: Utilities.getUuid(), room: room, date: body.date, rows: rows };
    locked_(function (store) {
      store.setProperty(key, JSON.stringify(entry));
    });
    return { ok: true };
  }

  /** Everything still waiting to be written into the WPS sheet. */
  function pull_() {
    var all = PropertiesService.getScriptProperties().getProperties();
    var entries = Object.keys(all)
      .filter(function (key) {
        return key.indexOf('entry ') === 0;
      })
      .sort()
      .map(function (key) {
        return JSON.parse(all[key]);
      });
    return { ok: true, entries: entries };
  }

  /** Removes what WPS has written, unless it was saved again in the meantime. */
  function done_(body) {
    locked_(function (store) {
      (body.entries || []).forEach(function (done) {
        var saved = store.getProperty(done.key);
        if (saved && JSON.parse(saved).stamp === done.stamp) store.deleteProperty(done.key);
      });
    });
    return { ok: true };
  }

  function locked_(work) {
    var lock = LockService.getScriptLock();
    lock.waitLock(30000);
    try {
      work(PropertiesService.getScriptProperties());
    } finally {
      lock.releaseLock();
    }
  }
