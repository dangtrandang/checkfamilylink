/**
 * Google Apps Script - Family Link Monitor Webhook (v1.3.1 - Vietnamese Clean UI)
 * Cập nhật: Triển khai -> Quản lý các bản triển khai -> Sửa (biểu tượng bút) -> Phiên bản mới -> Triển khai
 * (Giữ nguyên URL cũ, không cần sửa hay reboot máy con!)
 */
const WEBHOOK_KEY = "meocon0301";
const TARGET_EMAIL = "dangtrandang@gmail.com";
const WEB_PANEL_URL = "http://192.168.1.204:8080";

function friendlyTarget(raw, dynamicLabels) {
  const key = (raw || "").trim();
  if (dynamicLabels && dynamicLabels[key]) {
    return { name: dynamicLabels[key], sub: key };
  }
  const days = {
    "Thu 2": "Thứ 2", "Thu 3": "Thứ 3", "Thu 4": "Thứ 4",
    "Thu 5": "Thứ 5", "Thu 6": "Thứ 6", "Thu 7": "Thứ 7", "Chu nhat": "Chủ nhật"
  };
  if (days[key]) {
    return { name: "Tổng giờ " + days[key], sub: "Giới hạn toàn máy" };
  }
  if (key.indexOf(".") !== -1) {
    const parts = key.split(".");
    let last = parts[parts.length - 1];
    if ((last === "app" || last === "android") && parts.length > 1) last = parts[parts.length - 2];
    const nice = last.charAt(0).toUpperCase() + last.slice(1).replace(/[-_]/g, " ");
    return { name: nice, sub: key };
  }
  return { name: key, sub: "" };
}

function vietVal(v) {
  const s = (v || "").trim();
  if (s === "Khong gioi han") return "Không giới hạn";
  if (s === "Luon cho phep") return "Luôn cho phép";
  if (s === "Binh thuong") return "Bình thường";
  if (s === "Tat") return "Tắt";
  const m = s.match(/^(\d+)p$/);
  if (m) return m[1] + " phút";
  return s;
}

function escapeHtml(s) {
  return String(s || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function parseChangeLines(rawBody, dynamicLabels) {
  const items = [];
  const lines = String(rawBody || "").split("\n");
  const re = /^-\s*\[([^\]]+)\]\s*([^:]+):\s*(.+?)\s*->\s*(.+)$/;

  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].trim().match(re);
    if (!m) continue;
    const tag = m[1].trim();
    const target = friendlyTarget(m[2], dynamicLabels);
    const oldVal = vietVal(m[3]);
    const newVal = vietVal(m[4]);

    let label = tag;
    let level = "info"; // danger | warn | safe | info
    let bg = "#eff6ff", color = "#1d4ed8", border = "#3b82f6";

    if (tag === "GO GIOI HAN") {
      label = "Gỡ giới hạn"; level = "danger"; bg = "#fef2f2"; color = "#b91c1c"; border = "#ef4444";
    } else if (tag === "LUON CHO PHEP") {
      label = "Thêm Luôn cho phép"; level = "danger"; bg = "#fef2f2"; color = "#b91c1c"; border = "#ef4444";
    } else if (tag === "DOI GIOI HAN") {
      label = "Đổi giới hạn"; level = "warn"; bg = "#fffbeb"; color = "#b45309"; border = "#f59e0b";
    } else if (tag === "TONG GIO/NGAY") {
      label = "Đổi tổng giờ/ngày"; level = "warn"; bg = "#fffbeb"; color = "#b45309"; border = "#f59e0b";
    } else if (tag === "THEM GIOI HAN") {
      label = "Thêm giới hạn"; level = "safe"; bg = "#ecfdf5"; color = "#047857"; border = "#10b981";
    } else if (tag === "BO LUON CHO PHEP") {
      label = "Bỏ Luôn cho phép"; level = "safe"; bg = "#ecfdf5"; color = "#047857"; border = "#10b981";
    }

    items.push({ tag, label, level, bg, color, border, name: target.name, sub: target.sub, oldVal, newVal });
  }
  return items;
}

function doPost(e) {
  try {
    if (!e || !e.postData || !e.postData.contents) {
      return ContentService.createTextOutput("empty");
    }
    const data = JSON.parse(e.postData.contents);
    if (data.key !== WEBHOOK_KEY) {
      return ContentService.createTextOutput("denied");
    }

    const to = data.to || TARGET_EMAIL;
    const device = data.device || "Android";
    const rawBody = data.body || "";
    const dynamicLabels = data.labels || {};
    const nowStr = Utilities.formatDate(new Date(), "Asia/Ho_Chi_Minh", "HH:mm - dd/MM/yyyy");
    const items = parseChangeLines(rawBody, dynamicLabels);

    // Determine overall severity and smart Vietnamese subject
    let headerBg = "#1e3a8a";
    let headerIcon = "🛡️";
    let headerTitle = "Cập nhật Family Link";
    let subject = data.subject || ("[Family Link] Thông báo từ " + device);

    if (items.length > 0) {
      const hasDanger = items.some(function (x) { return x.level === "danger"; });
      const hasWarn = items.some(function (x) { return x.level === "warn"; });
      const first = items[0];
      const extra = items.length > 1 ? (" (+" + (items.length - 1) + " mục khác)") : "";

      if (hasDanger) {
        headerBg = "#b91c1c";
        headerIcon = "🚨";
        headerTitle = "Cảnh báo: Gỡ/Nới lỏng giới hạn!";
        subject = "🚨 [Family Link] " + first.label + ": " + first.name + extra;
      } else if (hasWarn) {
        headerBg = "#b45309";
        headerIcon = "⚠️";
        headerTitle = "Thay đổi giới hạn thời gian";
        subject = "⚠️ [Family Link] " + first.label + ": " + first.name + " (" + first.oldVal + " → " + first.newVal + ")" + extra;
      } else {
        headerBg = "#047857";
        headerIcon = "✅";
        headerTitle = "Đã cập nhật giới hạn mới";
        subject = "✅ [Family Link] " + first.label + ": " + first.name + " (" + first.newVal + ")" + extra;
      }
    }

    // Build clean HTML table rows
    let contentHtml = "";
    if (items.length > 0) {
      const rowsHtml = items.map(function (it) {
        const subHtml = it.sub
          ? '<div style="font-size:11px;color:#6b7280;margin-top:2px;">' + escapeHtml(it.sub) + '</div>'
          : '';
        return (
          '<tr>' +
            '<td style="padding:12px 10px;border-bottom:1px solid #f3f4f6;vertical-align:top;">' +
              '<span style="display:inline-block;font-size:11px;font-weight:700;padding:2px 8px;border-radius:12px;background:' + it.bg + ';color:' + it.color + ';border:1px solid ' + it.border + ';margin-bottom:4px;">' + escapeHtml(it.label) + '</span>' +
              '<div style="font-size:14px;font-weight:700;color:#111827;">' + escapeHtml(it.name) + '</div>' +
              subHtml +
            '</td>' +
            '<td style="padding:12px 10px;border-bottom:1px solid #f3f4f6;vertical-align:middle;text-align:center;color:#6b7280;font-size:13px;white-space:nowrap;">' +
              '<span style="text-decoration:line-through;">' + escapeHtml(it.oldVal) + '</span>' +
            '</td>' +
            '<td style="padding:12px 10px;border-bottom:1px solid #f3f4f6;vertical-align:middle;text-align:center;font-size:14px;font-weight:700;color:' + it.color + ';white-space:nowrap;">' +
              escapeHtml(it.newVal) +
            '</td>' +
          '</tr>'
        );
      }).join("");

      contentHtml =
        '<table style="width:100%;border-collapse:collapse;margin-top:8px;">' +
          '<thead>' +
            '<tr style="background:#f9fafb;border-bottom:2px solid #e5e7eb;">' +
              '<th style="padding:10px;text-align:left;font-size:12px;color:#4b5563;text-transform:uppercase;">Ứng dụng / Mục</th>' +
              '<th style="padding:10px;text-align:center;font-size:12px;color:#4b5563;text-transform:uppercase;">Cũ</th>' +
              '<th style="padding:10px;text-align:center;font-size:12px;color:#4b5563;text-transform:uppercase;">Mới</th>' +
            '</tr>' +
          '</thead>' +
          '<tbody>' + rowsHtml + '</tbody>' +
        '</table>';
    } else {
      contentHtml = '<p style="font-size:14px;color:#374151;line-height:1.6;margin:12px 0;">' +
        escapeHtml(rawBody).replace(/\n/g, "<br>") + '</p>';
    }

    const htmlBody =
      '<div style="font-family:-apple-system,BlinkMacSystemFont,Segoe UI,Roboto,Arial,sans-serif;max-width:600px;margin:0 auto;border:1px solid #e5e7eb;border-radius:14px;overflow:hidden;background:#ffffff;">' +
        '<div style="background:' + headerBg + ';color:#ffffff;padding:18px 20px;">' +
          '<div style="font-size:18px;font-weight:700;">' + headerIcon + ' ' + headerTitle + '</div>' +
          '<div style="font-size:12px;opacity:0.9;margin-top:4px;">Thiết bị: <b>' + escapeHtml(device) + '</b> &nbsp;•&nbsp; Thời gian: <b>' + nowStr + '</b></div>' +
        '</div>' +
        '<div style="padding:16px 20px;">' +
          contentHtml +
          '<div style="margin-top:18px;padding:12px 14px;background:#f9fafb;border-radius:10px;border:1px solid #e5e7eb;font-size:12px;color:#4b5563;">' +
            '🔎 Xem toàn bộ danh sách &amp; lịch sử tại Web Panel (cùng Wi-Fi): ' +
            '<a href="' + WEB_PANEL_URL + '" style="color:#2563eb;font-weight:600;text-decoration:none;">' + WEB_PANEL_URL + '</a>' +
          '</div>' +
        '</div>' +
        '<div style="padding:10px 20px;background:#f3f4f6;font-size:11px;color:#6b7280;text-align:center;">' +
          'Thông báo tự động từ hệ thống giám sát Family Link (familylink-cleanup)' +
        '</div>' +
      '</div>';

    // Plain text fallback in clean Vietnamese
    const plainBody = items.length > 0
      ? ("Phát hiện thay đổi Family Link trên " + device + " lúc " + nowStr + ":\n\n" +
         items.map(function (it) {
           return "• [" + it.label + "] " + it.name + ": " + it.oldVal + " → " + it.newVal;
         }).join("\n") +
         "\n\nWeb Panel: " + WEB_PANEL_URL)
      : rawBody;

    MailApp.sendEmail({
      to: to,
      subject: subject,
      body: plainBody,
      htmlBody: htmlBody
    });

    return ContentService.createTextOutput("ok");
  } catch (err) {
    return ContentService.createTextOutput("error: " + err.message);
  }
}

function doGet() {
  return ContentService.createTextOutput("Family Link Webhook v1.3.1 is running.");
}
