/**
 * POS Bán Nước — Google Apps Script Cloud Server (Chạy 24/7 trên Google Drive)
 *
 * Lưu trữ song song trong Google Drive Folder (mặc định: "POS_Ban_Nuoc_Database"):
 *   1. pos_shared_db.json     : Cơ sở dữ liệu JSON đồng bộ nhanh 2 chiều cho App/Web/APK
 *   2. POS_Don_Hang_Thong_Ke  : Google Sheets 4 tab (Don_Hang, Nhat_Ky_Audit, Menu_Gia, Nhan_Vien)
 *
 * Triển khai (Deploy):
 *   1. Vào https://script.google.com -> Dự án mới -> dán toàn bộ mã này vào Code.gs
 *   2. Chọn Deploy -> New deployment -> Web app:
 *      - Execute as: Me (Chính tài khoản Google Drive lưu trữ)
 *      - Who has access: Anyone (Mọi thiết bị dùng app/POS đều đồng bộ được)
 *   3. Sao chép URL Web app (https://script.google.com/macros/s/.../exec) dán vào POS.
 */

var DEFAULT_FOLDER_NAME = 'POS_Ban_Nuoc_Database';
var DB_FILE_NAME = 'pos_shared_db.json';
var SHEET_FILE_NAME = 'POS_Don_Hang_Thong_Ke';

var PROP_FOLDER_ID = 'POS_GDRIVE_FOLDER_ID';
var PROP_DB_FILE_ID = 'POS_GDRIVE_DB_FILE_ID';
var PROP_SHEET_ID = 'POS_GDRIVE_SHEET_ID';
var PROP_REDIRECT_URL = 'POS_REDIRECT_GDRIVE_URL';

function jsonResponse(obj) {
  return ContentService
    .createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}

function extractDriveId(rawInput) {
  var raw = String(rawInput || '').trim();
  if (!raw) return '';
  var folderMatch = raw.match(/\/folders\/([a-zA-Z0-9_-]{15,})/);
  if (folderMatch) return folderMatch[1];
  var idParam = raw.match(/[?&]id=([a-zA-Z0-9_-]{15,})/);
  if (idParam) return idParam[1];
  if (/^[a-zA-Z0-9_-]{15,}$/.test(raw)) return raw;
  return '';
}

function getOrCreateFolder(requestedFolderInput) {
  var props = PropertiesService.getScriptProperties();
  var reqId = extractDriveId(requestedFolderInput);
  if (reqId) {
    try {
      var target = DriveApp.getFolderById(reqId);
      props.setProperty(PROP_FOLDER_ID, target.getId());
      return target;
    } catch (err) {
      throw new Error('Không tìm thấy hoặc chưa cấp quyền thư mục Drive ID: ' + reqId);
    }
  }

  var savedId = props.getProperty(PROP_FOLDER_ID) || '';
  if (savedId) {
    try {
      var existingById = DriveApp.getFolderById(savedId);
      if (!existingById.isTrashed()) return existingById;
    } catch (_) {}
  }

  var folders = DriveApp.getFoldersByName(DEFAULT_FOLDER_NAME);
  if (folders.hasNext()) {
    var found = folders.next();
    props.setProperty(PROP_FOLDER_ID, found.getId());
    return found;
  }

  var created = DriveApp.createFolder(DEFAULT_FOLDER_NAME);
  props.setProperty(PROP_FOLDER_ID, created.getId());
  return created;
}

function getOrCreateDbFile(folder) {
  var props = PropertiesService.getScriptProperties();
  var savedFileId = props.getProperty(PROP_DB_FILE_ID) || '';
  if (savedFileId) {
    try {
      var f = DriveApp.getFileById(savedFileId);
      if (!f.isTrashed()) {
        if (!fileIsInFolder(f, folder.getId())) {
          f.moveTo(folder);
        }
        return f;
      }
    } catch (_) {}
  }

  var files = folder.getFilesByName(DB_FILE_NAME);
  if (files.hasNext()) {
    var existing = files.next();
    props.setProperty(PROP_DB_FILE_ID, existing.getId());
    return existing;
  }

  var emptyDb = createDefaultDb();
  var created = folder.createFile(
    DB_FILE_NAME,
    JSON.stringify(emptyDb, null, 2),
    MimeType.PLAIN_TEXT
  );
  props.setProperty(PROP_DB_FILE_ID, created.getId());
  return created;
}

function fileIsInFolder(fileOrFolder, targetFolderId) {
  try {
    var parents = fileOrFolder.getParents();
    while (parents.hasNext()) {
      if (parents.next().getId() === targetFolderId) return true;
    }
  } catch (_) {}
  return false;
}

function createDefaultDb() {
  return {
    revision: 0,
    updatedAt: new Date().toISOString(),
    drinks: [],
    toppings: [],
    salesRecords: [],
    auditLogs: [],
    deletedSaleIds: [],
    users: [],
    accounts: {},
    defaultPrinter: {
      connectionMode: 'LAN_DIRECT',
      lanIp: '192.168.1.111',
      lanPort: 9100,
      autoPrint: true,
      command: 'ESCPOS',
      paperSize: '50x30',
      customSpecs: null,
    },
    redirectGdriveUrl: '',
  };
}

function loadDbFromFile(file) {
  var db = createDefaultDb();
  try {
    var raw = file.getBlob().getDataAsString('UTF-8');
    if (raw && raw.trim()) {
      var parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object') {
        for (var k in db) {
          if (Object.prototype.hasOwnProperty.call(parsed, k)) {
            db[k] = parsed[k];
          }
        }
      }
    }
  } catch (_) {}
  if (!Array.isArray(db.drinks)) db.drinks = [];
  if (!Array.isArray(db.toppings)) db.toppings = [];
  if (!Array.isArray(db.salesRecords)) db.salesRecords = [];
  if (!Array.isArray(db.auditLogs)) db.auditLogs = [];
  if (!Array.isArray(db.deletedSaleIds)) db.deletedSaleIds = [];
  if (!Array.isArray(db.users)) db.users = [];
  if (!db.accounts || typeof db.accounts !== 'object') db.accounts = {};
  if (!db.defaultPrinter || typeof db.defaultPrinter !== 'object') {
    db.defaultPrinter = createDefaultDb().defaultPrinter;
  }
  db.redirectGdriveUrl = String(db.redirectGdriveUrl || '');
  return db;
}

function saveDbToFile(file, db) {
  file.setContent(JSON.stringify(db, null, 2));
}

function pickNewerSaleRecord(existing, incoming) {
  var adjEx = String((existing && existing.adjustedAt) || '');
  var adjIn = String((incoming && incoming.adjustedAt) || '');
  var stEx = String((existing && existing.status) || 'ACTIVE').toUpperCase();
  var stIn = String((incoming && incoming.status) || 'ACTIVE').toUpperCase();

  if (adjIn && adjIn > adjEx) return incoming;
  if (adjEx && adjEx > adjIn) return existing;
  if (stEx === 'ACTIVE' && stIn !== 'ACTIVE') return incoming;
  if (stIn === 'ACTIVE' && stEx !== 'ACTIVE') return existing;
  return JSON.stringify(incoming).length >= JSON.stringify(existing).length ? incoming : existing;
}

function mergeAccountSettings(db, payload) {
  var changed = false;
  var accounts = db.accounts || {};
  var force = payload.fullMigration === true;

  if (payload.accounts && typeof payload.accounts === 'object') {
    for (var uname in payload.accounts) {
      if (!Object.prototype.hasOwnProperty.call(payload.accounts, uname)) continue;
      var cleanU = String(uname || '').trim().toLowerCase();
      var incomingEntry = payload.accounts[uname];
      if (!cleanU || !incomingEntry || typeof incomingEntry !== 'object') continue;

      var existingEntry = accounts[cleanU];
      var inTime = String(incomingEntry.updatedAt || '');
      var exTime = String((existingEntry && existingEntry.updatedAt) || '');
      if (force || !existingEntry || (inTime && inTime >= exTime)) {
        var nextPrinter = incomingEntry.printer && typeof incomingEntry.printer === 'object'
          ? incomingEntry.printer
          : incomingEntry;
        var normalized = {
          printer: nextPrinter,
          updatedAt: inTime || new Date().toISOString(),
        };
        if (JSON.stringify(existingEntry) !== JSON.stringify(normalized)) {
          accounts[cleanU] = normalized;
          changed = true;
        }
      }
    }
  }

  if (payload.defaultPrinter && typeof payload.defaultPrinter === 'object') {
    if (force || !db.defaultPrinter || JSON.stringify(db.defaultPrinter) !== JSON.stringify(payload.defaultPrinter)) {
      db.defaultPrinter = payload.defaultPrinter;
      changed = true;
    }
  }

  db.accounts = accounts;
  return changed;
}

function mergeDatabase(db, payload) {
  var changed = false;
  var nowIso = new Date().toISOString();
  var force = payload.fullMigration === true;

  var deletedMap = {};
  for (var i = 0; i < db.deletedSaleIds.length; i++) {
    if (db.deletedSaleIds[i]) deletedMap[String(db.deletedSaleIds[i])] = true;
  }
  if (Array.isArray(payload.deletedSaleIds)) {
    for (var j = 0; j < payload.deletedSaleIds.length; j++) {
      var dx = String(payload.deletedSaleIds[j] || '');
      if (dx && !deletedMap[dx]) {
        deletedMap[dx] = true;
        changed = true;
      }
    }
  }

  if (payload.resetAll === true) {
    db.drinks = [];
    db.toppings = [];
    db.salesRecords = [];
    db.auditLogs = [];
    changed = true;
  } else {
    if (Array.isArray(payload.drinks) && (payload.replaceMenu === true || force || db.drinks.length === 0)) {
      if (JSON.stringify(payload.drinks) !== JSON.stringify(db.drinks)) {
        db.drinks = payload.drinks;
        changed = true;
      }
    }

    if (Array.isArray(payload.toppings) && (payload.replaceMenu === true || force || db.toppings.length === 0)) {
      if (JSON.stringify(payload.toppings) !== JSON.stringify(db.toppings)) {
        db.toppings = payload.toppings;
        changed = true;
      }
    }

    var salesById = {};
    for (var sIdx = 0; sIdx < db.salesRecords.length; sIdx++) {
      var exRec = db.salesRecords[sIdx];
      if (exRec && exRec.id && !deletedMap[String(exRec.id)]) {
        salesById[String(exRec.id)] = exRec;
      }
    }
    if (Array.isArray(payload.salesRecords)) {
      for (var pIdx = 0; pIdx < payload.salesRecords.length; pIdx++) {
        var inRec = payload.salesRecords[pIdx];
        if (!inRec || !inRec.id) continue;
        var rid = String(inRec.id);
        if (deletedMap[rid]) continue;
        if (!salesById[rid]) {
          salesById[rid] = inRec;
          changed = true;
        } else {
          var picked = pickNewerSaleRecord(salesById[rid], inRec);
          if (JSON.stringify(picked) !== JSON.stringify(salesById[rid])) {
            salesById[rid] = picked;
            changed = true;
          }
        }
      }
    }
    var nextSales = [];
    for (var sid in salesById) {
      if (Object.prototype.hasOwnProperty.call(salesById, sid)) nextSales.push(salesById[sid]);
    }
    nextSales.sort(function (a, b) {
      return String((b && b.createdAt) || '').localeCompare(String((a && a.createdAt) || ''));
    });
    if (JSON.stringify(nextSales) !== JSON.stringify(db.salesRecords)) {
      db.salesRecords = nextSales;
      changed = true;
    }

    var logsById = {};
    for (var lIdx = 0; lIdx < db.auditLogs.length; lIdx++) {
      var exLog = db.auditLogs[lIdx];
      if (!exLog || !exLog.id) continue;
      var origId = String(exLog.originalRecordId || '');
      var newId = String(exLog.newRecordId || '');
      if (!deletedMap[origId] && !deletedMap[newId]) {
        logsById[String(exLog.id)] = exLog;
      }
    }
    if (Array.isArray(payload.auditLogs)) {
      for (var alIdx = 0; alIdx < payload.auditLogs.length; alIdx++) {
        var inLog = payload.auditLogs[alIdx];
        if (!inLog || !inLog.id) continue;
        var lid = String(inLog.id);
        var lOrig = String(inLog.originalRecordId || '');
        var lNew = String(inLog.newRecordId || '');
        if (deletedMap[lOrig] || deletedMap[lNew]) continue;
        if (!logsById[lid]) {
          logsById[lid] = inLog;
          changed = true;
        }
      }
    }
    var nextLogs = [];
    for (var logKey in logsById) {
      if (Object.prototype.hasOwnProperty.call(logsById, logKey)) nextLogs.push(logsById[logKey]);
    }
    nextLogs.sort(function (a, b) {
      return String((b && b.createdAt) || '').localeCompare(String((a && a.createdAt) || ''));
    });
    if (JSON.stringify(nextLogs) !== JSON.stringify(db.auditLogs)) {
      db.auditLogs = nextLogs;
      changed = true;
    }
  }

  if (Array.isArray(payload.users) && payload.users.length > 0) {
    if (payload.replaceUsers === true || force || db.users.length === 0) {
      if (JSON.stringify(payload.users) !== JSON.stringify(db.users)) {
        db.users = payload.users;
        changed = true;
      }
    } else {
      var usersByName = {};
      for (var uIdx = 0; uIdx < db.users.length; uIdx++) {
        var exU = db.users[uIdx];
        if (exU && exU.username) usersByName[String(exU.username).toLowerCase()] = exU;
      }
      var usersChanged = false;
      for (var iuIdx = 0; iuIdx < payload.users.length; iuIdx++) {
        var inU = payload.users[iuIdx];
        if (!inU || !inU.username) continue;
        var uk = String(inU.username).toLowerCase();
        if (!usersByName[uk]) {
          usersByName[uk] = inU;
          db.users.push(inU);
          usersChanged = true;
        }
      }
      if (usersChanged) changed = true;
    }
  }

  if (mergeAccountSettings(db, payload)) {
    changed = true;
  }

  var delList = [];
  for (var dk in deletedMap) {
    if (Object.prototype.hasOwnProperty.call(deletedMap, dk)) delList.push(dk);
  }
  if (delList.length > 2000) delList = delList.slice(delList.length - 2000);
  db.deletedSaleIds = delList;

  if (changed) {
    db.revision = Number(db.revision || 0) + 1;
    db.updatedAt = nowIso;
  }
  return changed;
}

function getOrCreateSpreadsheet(folder) {
  var props = PropertiesService.getScriptProperties();
  var savedSheetId = props.getProperty(PROP_SHEET_ID) || '';
  if (savedSheetId) {
    try {
      var ssFile = DriveApp.getFileById(savedSheetId);
      if (!ssFile.isTrashed()) {
        if (!fileIsInFolder(ssFile, folder.getId())) {
          ssFile.moveTo(folder);
        }
        return { ss: SpreadsheetApp.openById(savedSheetId), created: false };
      }
    } catch (_) {}
  }

  var existingFiles = folder.getFilesByName(SHEET_FILE_NAME);
  if (existingFiles.hasNext()) {
    var foundFile = existingFiles.next();
    props.setProperty(PROP_SHEET_ID, foundFile.getId());
    return { ss: SpreadsheetApp.openById(foundFile.getId()), created: false };
  }

  var ss = SpreadsheetApp.create(SHEET_FILE_NAME);
  var newFile = DriveApp.getFileById(ss.getId());
  newFile.moveTo(folder);
  props.setProperty(PROP_SHEET_ID, ss.getId());
  return { ss: ss, created: true };
}

function writeSheetTable(ss, sheetName, headers, rows) {
  var sheet = ss.getSheetByName(sheetName);
  if (!sheet) {
    sheet = ss.insertSheet(sheetName);
  }
  sheet.clearContents();
  var values = [headers].concat(rows);
  sheet.getRange(1, 1, values.length, headers.length).setValues(values);
  var headerRange = sheet.getRange(1, 1, 1, headers.length);
  headerRange.setFontWeight('bold');
  headerRange.setBackground('#00695c');
  headerRange.setFontColor('#ffffff');
  sheet.setFrozenRows(1);
}

function syncSpreadsheetSnapshot(folder, db, forceWrite) {
  var info = getOrCreateSpreadsheet(folder);
  var ss = info.ss;
  if (!forceWrite && !info.created) {
    return ss.getUrl();
  }

  var saleRows = (db.salesRecords || []).map(function (r) {
    return [
      r.id || '',
      r.createdAt || '',
      r.drinkName || '',
      r.size || 'M',
      Number(r.quantity || 1),
      Number(r.totalAmount || 0),
      r.paymentMethod === 'TRANSFER' ? 'Chuyển khoản' : 'Tiền mặt',
      r.customerName || 'Khách lẻ',
      r.createdBy || '',
      r.status || 'ACTIVE',
      r.sugarLevel || '',
      r.iceLevel || '',
      Array.isArray(r.toppings) ? r.toppings.join(', ') : '',
      r.adjustmentReason || '',
      r.adjustedBy || '',
      r.adjustedAt || '',
    ];
  });
  writeSheetTable(
    ss,
    'Don_Hang',
    [
      'Mã đơn', 'Thời gian', 'Tên món', 'Size', 'Số lượng', 'Thành tiền (đ)',
      'Thanh toán', 'Khách hàng', 'Nhân viên', 'Trạng thái', 'Đường', 'Đá',
      'Topping', 'Lý do sửa/huỷ', 'Người sửa', 'Thời gian sửa',
    ],
    saleRows
  );

  var auditRows = (db.auditLogs || []).map(function (l) {
    return [
      l.id || '',
      l.createdAt || '',
      l.actionType || '',
      l.originalRecordId || '',
      l.newRecordId || '',
      l.oldSummary || '',
      l.newSummary || '',
      Number(l.amountDiff || 0),
      l.reason || '',
      l.performedBy || '',
    ];
  });
  writeSheetTable(
    ss,
    'Nhat_Ky_Audit',
    ['Mã log', 'Thời gian', 'Loại', 'Đơn gốc', 'Đơn mới', 'Nội dung cũ', 'Nội dung mới', 'Chênh lệch (đ)', 'Lý do', 'Thực hiện'],
    auditRows
  );

  var menuRows = [];
  (db.drinks || []).forEach(function (d) {
    menuRows.push([
      'Đồ uống',
      d.id || '',
      d.category || 'Khác',
      d.name || '',
      Number(d.basePrice || 0),
      Number(d.sizeLExtra || 0),
      d.isActive === false ? 'Ẩn' : 'Đang bán',
    ]);
  });
  (db.toppings || []).forEach(function (t) {
    menuRows.push([
      'Topping',
      t.id || '',
      'Topping',
      t.name || '',
      Number(t.price || 0),
      0,
      t.isActive === false ? 'Ẩn' : 'Đang bán',
    ]);
  });
  writeSheetTable(
    ss,
    'Menu_Gia',
    ['Loại', 'Mã', 'Danh mục', 'Tên', 'Giá gốc / Topping (đ)', 'Phụ thu Size L (đ)', 'Trạng thái'],
    menuRows
  );

  var userRows = (db.users || []).map(function (u) {
    return [
      u.username || '',
      u.displayName || '',
      u.role || 'staff',
      u.isActive === false ? 'Đã khoá' : 'Hoạt động',
      u.createdAt || '',
    ];
  });
  writeSheetTable(
    ss,
    'Nhan_Vien',
    ['Username', 'Tên hiển thị', 'Vai trò', 'Trạng thái', 'Ngày tạo'],
    userRows
  );

  var defaultSheet = ss.getSheetByName('Sheet1') || ss.getSheetByName('Trang tính1');
  if (defaultSheet && ss.getSheets().length > 1) {
    try { ss.deleteSheet(defaultSheet); } catch (_) {}
  }
  return ss.getUrl();
}

function buildSyncPayload(db, folder, sheetUrl) {
  var props = PropertiesService.getScriptProperties();
  var redirectUrl = String(props.getProperty(PROP_REDIRECT_URL) || db.redirectGdriveUrl || '');
  return {
    ok: true,
    storageMode: 'google_drive',
    revision: Number(db.revision || 0),
    updatedAt: db.updatedAt || '',
    drinks: db.drinks || [],
    toppings: db.toppings || [],
    salesRecords: db.salesRecords || [],
    auditLogs: db.auditLogs || [],
    deletedSaleIds: db.deletedSaleIds || [],
    users: db.users || [],
    accounts: db.accounts || {},
    defaultPrinter: db.defaultPrinter || createDefaultDb().defaultPrinter,
    gdriveFolderId: folder.getId(),
    gdriveFolderUrl: folder.getUrl(),
    sheetUrl: sheetUrl || '',
    redirectGdriveUrl: redirectUrl,
  };
}

function doGet(e) {
  try {
    var folderInput = (e && e.parameter && e.parameter.folderUrl) || '';
    var folder = getOrCreateFolder(folderInput);
    var file = getOrCreateDbFile(folder);
    var db = loadDbFromFile(file);
    var sheetUrl = syncSpreadsheetSnapshot(folder, db, false);
    return jsonResponse(buildSyncPayload(db, folder, sheetUrl));
  } catch (err) {
    return jsonResponse({ ok: false, error: String(err && err.message ? err.message : err) });
  }
}

function doPost(e) {
  var lock = LockService.getScriptLock();
  lock.waitLock(25000);
  try {
    var raw = (e && e.postData && e.postData.contents) ? e.postData.contents : '{}';
    var payload = {};
    try {
      payload = JSON.parse(raw);
    } catch (parseErr) {
      return jsonResponse({ ok: false, error: 'JSON không hợp lệ: ' + parseErr.message });
    }
    if (!payload || typeof payload !== 'object') payload = {};

    var action = String(payload.action || 'sync').toLowerCase();
    var folder = getOrCreateFolder(payload.folderUrl || payload.gdriveFolderId || '');
    var file = getOrCreateDbFile(folder);
    var db = loadDbFromFile(file);

    if (action === 'set_redirect') {
      var newTarget = String(payload.redirectGdriveUrl || '').trim();
      var props = PropertiesService.getScriptProperties();
      props.setProperty(PROP_REDIRECT_URL, newTarget);
      db.redirectGdriveUrl = newTarget;
      db.updatedAt = new Date().toISOString();
      saveDbToFile(file, db);
      var shUrl = syncSpreadsheetSnapshot(folder, db, false);
      return jsonResponse(buildSyncPayload(db, folder, shUrl));
    }

    var changed = mergeDatabase(db, payload);
    if (changed || payload.fullMigration === true) {
      saveDbToFile(file, db);
    }
    var sheetUrl = syncSpreadsheetSnapshot(folder, db, changed || payload.fullMigration === true);
    return jsonResponse(buildSyncPayload(db, folder, sheetUrl));
  } catch (err) {
    return jsonResponse({ ok: false, error: String(err && err.message ? err.message : err) });
  } finally {
    try { lock.releaseLock(); } catch (_) {}
  }
}
