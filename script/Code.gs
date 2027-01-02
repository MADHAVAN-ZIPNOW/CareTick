  /**
  * CareTick relay: sends chart photos to Team Pulse, which reads them with the shared
  * Claude account, and writes the checked marks, with their colours, into a shared
  * Google Sheet. No paid API key is needed.
  *
  * Setup at script.google.com: in Project Settings > Script properties add
  *   POOL_APP_KEY  CareTick's key, the same one listed in Team Pulse's POOL_APPS
  *   ACCESS_CODE   a long secret word; the same one goes into CareTick
  *   SHEET_LINK    the link of the Google Sheet to fill
  * Then run testSetup once, and deploy as a Web app.
  * Without SHEET_LINK the marks wait for the script in a WPS sheet instead.
  */

  var TEAMPULSE_URL = 'https://team-pulse-mj1g.onrender.com';
  var STATUSES = ['complete', 'incomplete', 'doctor_sign', 'na', 'unclear'];
  // The sheet's own marks and colours.
  var CELLS = {
    complete: ['✓', '#92d050'],
    incomplete: ['×', '#ff0000'],
    doctor_sign: ['×', '#3399ff'],
    na: ['N/A', '#c0c0c0'],
  };
  var MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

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
    if (link_()) Logger.log('The sheet opens: ' + sheet_().getName());
    else Logger.log('SHEET_LINK is not set, so no Google Sheet is filled.');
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
    if (link_()) {
      var result;
      locked_(function () {
        result = fill_(sheet_(), room, body.date, rows, String(body.patient || '').trim());
      });
      return result;
    }
    var key = 'entry ' + body.date + ' ' + room;
    var entry = { key: key, stamp: Utilities.getUuid(), room: room, date: body.date, rows: rows };
    locked_(function (store) {
      store.setProperty(key, JSON.stringify(entry));
    });
    return { ok: true };
  }

  function link_() {
    return (PropertiesService.getScriptProperties().getProperty('SHEET_LINK') || '').trim();
  }

  function sheet_() {
    var book = SpreadsheetApp.openByUrl(link_());
    return book.getSheetByName('PS1') || book.getSheets()[0];
  }

  function key_(text) {
    return String(text).trim().toLowerCase().replace(/\s+/g, ' ');
  }

  /** A date cell as "month-day", however it is shown. */
  function day_(value, shown) {
    if (value instanceof Date) return value.getMonth() + 1 + '-' + value.getDate();
    var found = /^(\d{1,2})[- ]([A-Za-z]{3})/.exec(shown);
    return found ? MONTHS.indexOf(found[2].toLowerCase()) + 1 + '-' + Number(found[1]) : '';
  }

  /** The words of a patient's name that tell one person from another. */
  function words_(name) {
    return String(name).toLowerCase().split(/[^\p{L}\p{M}]+/u).filter(function (word) {
      return word.length > 2 && ['mrs', 'miss', 'baby', 'master', 'smt', 'shri'].indexOf(word) < 0;
    });
  }

  /**
  * Writes one patient file into its column, so that one person is never in the
  * sheet twice: the column of this person in this room, else of this room on this
  * date, else the first empty one. The patient's name is kept as a note on the
  * room heading. A form that was not photographed never replaces what a
  * cell already holds.
  */
  function fill_(sheet, room, date, rows, patient) {
    var area = sheet.getRange(1, 1, 200, Math.min(sheet.getMaxColumns(), 52));
    var shown = area.getDisplayValues();
    var values = area.getValues();
    var head = -1;
    for (var h = 0; h < 58 && head < 0; h++) {
      if (key_(shown[h][1]) === 'name of documents') head = h;
    }
    if (head < 0) throw new Error('"Name of documents" was not found in column B.');

    var at = {};
    var last = head + 1;
    for (var r = head + 2; r < shown.length; r++) {
      var name = key_(shown[r][1]);
      if (name) {
        at[name] = r;
        last = r;
      }
    }

    var parts = date.split('-').map(Number);
    var wanted = parts[1] + '-' + parts[2];
    var column = -1;
    var c;
    var notes = area.getNotes()[head];
    var names = words_(patient);
    var sameDay = -1;
    for (c = 2; c < shown[0].length && column < 0; c++) {
      var heading = shown[head][c].trim();
      if (!heading) continue;
      var others = words_(notes[c]);
      var samePerson = names.some(function (word) {
        return others.indexOf(word) >= 0;
      });
      var today = day_(values[head + 1][c], shown[head + 1][c]) === wanted;
      if (samePerson && (heading === room || today)) column = c;
      // Another name in the same room is another person.
      else if (sameDay < 0 && today && heading === room && (!names.length || !others.length)) sameDay = c;
    }
    if (column < 0) column = sameDay;
    var existed = column >= 0;
    for (c = 2; c < shown[0].length && column < 0; c++) {
      if (!shown[head][c].trim() && !shown[head + 1][c].trim()) column = c;
    }
    if (column < 0) throw new Error('There is no empty column left in the sheet.');

    // A form the sheet does not have yet gets a new row under the last one.
    rows.forEach(function (row) {
      if (at[key_(row.name)] !== undefined) return;
      var number = Number(shown[last][0]);
      last++;
      at[key_(row.name)] = last;
      sheet.getRange(last, 1, 1, shown[0].length).copyTo(sheet.getRange(last + 1, 1, 1, shown[0].length), { formatOnly: true });
      sheet.getRange(last + 1, 2).setValue(row.name);
      if (number) {
        sheet.getRange(last + 1, 1).setValue(number + 1);
        shown[last][0] = String(number + 1);
      }
    });

    if (!shown[head][column].trim()) {
      sheet.getRange(head + 1, column + 1).setValue(/^\d+$/.test(room) ? Number(room) : room);
      // Noon, so that a time zone difference cannot move it to another day.
      sheet.getRange(head + 2, column + 1).setValue(new Date(parts[0], parts[1] - 1, parts[2], 12)).setNumberFormat('d-mmm');
    }

    if (patient && !notes[column]) sheet.getRange(head + 1, column + 1).setNote(patient);

    var marks = {};
    var changed = 0;
    // What a cell holds for this patient. A column taken for the first time has
    // no heading, so any mark already in it is a leftover and is written over.
    var held = function (line) {
      return existed ? String(shown[line][column] || '').trim() : '';
    };
    Object.keys(at).forEach(function (name) {
      if (!held(at[name])) marks[at[name]] = 'na';
    });
    rows.forEach(function (row) {
      var line = at[key_(row.name)];
      if (!(row.keep && held(line))) marks[line] = row.status;
    });
    // The whole column is read and written once, which is far quicker than
    // one request for every cell.
    var first = head + 2;
    var cells = sheet.getRange(first + 1, column + 1, last - first + 1, 1);
    var texts = cells.getValues();
    var colours = cells.getBackgrounds();
    Object.keys(marks).forEach(function (line) {
      var cell = CELLS[marks[line]];
      var i = Number(line) - first;
      // Only a cell that really changes is counted.
      if (String(shown[line][column] || '').trim() === cell[0] && colours[i][0] === cell[1]) return;
      texts[i][0] = cell[0];
      colours[i][0] = cell[1];
      changed++;
    });
    if (changed) cells.setValues(texts).setBackgrounds(colours).setHorizontalAlignment('center');
    var letter = column < 26 ? '' : 'A';
    return { ok: true, existed: existed, column: letter + String.fromCharCode(65 + (column % 26)), changed: changed };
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
