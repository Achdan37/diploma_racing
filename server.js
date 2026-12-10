require("dotenv").config();
const express = require("express");
const cors = require("cors");
const mysql = require("mysql2/promise");
const bcrypt = require("bcryptjs");
const jwt = require("jsonwebtoken");

const app = express();
app.use(cors({ exposedHeaders: ["X-Total-Count"] }));
app.use(express.json({ limit: "20mb" }));

const db = mysql.createPool({
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT) || 3306,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  ssl: process.env.DB_SSL === "true" ? { minVersion: "TLSv1.2" } : undefined,
});

// Nilai ENUM di database -> nilai yang dipakai aplikasi Flutter
const toApp = { mekanik: "mechanic", owner: "owner" };

// Middleware: wajib kirim header "Authorization: Bearer <token>"
function auth(req, res, next) {
  const header = req.headers.authorization || "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : null;
  if (!token) {
    return res.status(401).json({ message: "Belum login" });
  }
  try {
    req.user = jwt.verify(token, process.env.JWT_SECRET);
    next();
  } catch (e) {
    return res
      .status(401)
      .json({ message: "Sesi tidak valid, silakan login ulang" });
  }
}

// LOGIN: hanya username + password, role diambil dari database
app.post("/api/login", async (req, res) => {
  try {
    const { username, password } = req.body;
    if (!username || !password) {
      return res.status(400).json({ message: "Data login tidak lengkap" });
    }

    const [rows] = await db.query(
      "SELECT id, name, username, password_hash, role, is_active FROM users WHERE username = ?",
      [username],
    );
    const u = rows[0];

    if (!u || !(await bcrypt.compare(password, u.password_hash))) {
      return res.status(401).json({ message: "Username atau password salah" });
    }
    if (!u.is_active) {
      return res.status(403).json({ message: "Akun tidak aktif" });
    }

    const token = jwt.sign({ id: u.id, role: u.role }, process.env.JWT_SECRET, {
      expiresIn: "1d",
    });
    res.json({
      token,
      user: {
        id: u.id,
        name: u.name,
        username: u.username,
        role: toApp[u.role],
      },
    });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// GANTI PASSWORD: wajib password lama yang benar
app.put("/api/change-password", auth, async (req, res) => {
  try {
    const { oldPassword, newPassword } = req.body;

    if (!oldPassword || !newPassword) {
      return res
        .status(400)
        .json({ message: "Password lama dan baru wajib diisi" });
    }
    if (newPassword.length < 6) {
      return res
        .status(400)
        .json({ message: "Password baru minimal 6 karakter" });
    }

    const [rows] = await db.query(
      "SELECT password_hash FROM users WHERE id = ?",
      [req.user.id],
    );
    const u = rows[0];
    if (!u) {
      return res.status(404).json({ message: "User tidak ditemukan" });
    }

    const oldOk = await bcrypt.compare(oldPassword, u.password_hash);
    if (!oldOk) {
      return res.status(400).json({ message: "Password lama salah" });
    }

    const newHash = await bcrypt.hash(newPassword, 10);
    await db.query("UPDATE users SET password_hash = ? WHERE id = ?", [
      newHash,
      req.user.id,
    ]);

    res.json({ message: "Password berhasil diganti" });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// UPDATE PROFIL: ubah nama dan/atau username user yang sedang login
app.put("/api/profile", auth, async (req, res) => {
  try {
    const hasName = req.body.name !== undefined;
    const hasUsername = req.body.username !== undefined;

    if (!hasName && !hasUsername) {
      return res.status(400).json({ message: "Tidak ada data yang diubah" });
    }

    const fields = [];
    const values = [];

    if (hasName) {
      const name = String(req.body.name || "").trim();
      if (!name) {
        return res.status(400).json({ message: "Nama tidak boleh kosong" });
      }
      if (name.length > 45) {
        return res.status(400).json({ message: "Nama maksimal 45 karakter" });
      }
      fields.push("name = ?");
      values.push(name);
    }

    if (hasUsername) {
      const username = String(req.body.username || "").trim();
      if (!username) {
        return res.status(400).json({ message: "Username tidak boleh kosong" });
      }
      if (username.length < 3 || username.length > 50) {
        return res.status(400).json({ message: "Username harus 3-50 karakter" });
      }
      if (!/^[A-Za-z0-9_.]+$/.test(username)) {
        return res.status(400).json({
          message: "Username hanya boleh huruf, angka, titik, dan underscore",
        });
      }
      fields.push("username = ?");
      values.push(username);
    }

    values.push(req.user.id);
    await db.query(`UPDATE users SET ${fields.join(", ")} WHERE id = ?`, values);

    const [rows] = await db.query(
      "SELECT name, username FROM users WHERE id = ?",
      [req.user.id],
    );
    res.json({
      message: "Profil berhasil diperbarui",
      name: rows[0].name,
      username: rows[0].username,
    });
  } catch (e) {
    if (e.code === "ER_DUP_ENTRY") {
      return res.status(409).json({ message: "Username sudah dipakai" });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// ================= DATA MOTOR =================
// Motor dipakai bersama: semua user yang login melihat dan mengelola semua motor.
// Kolom user_id hanya mencatat siapa yang menambahkan.

// Ambil semua motor
app.get("/api/motors", auth, async (req, res) => {
  try {
    const [rows] = await db.query(
      "SELECT id, name, type FROM motors ORDER BY id",
    );
    res.json(rows);
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Tambah motor
app.post("/api/motors", auth, async (req, res) => {
  try {
    const name = (req.body.name || "").trim();
    const type = parseInt(req.body.type, 10);

    if (!name) {
      return res.status(400).json({ message: "Nama motor wajib diisi" });
    }
    if (name.length > 60) {
      return res.status(400).json({ message: "Nama motor maksimal 60 karakter" });
    }
    if (!Number.isInteger(type) || type < 0 || type > 65535) {
      return res.status(400).json({ message: "Tipe motor harus berupa angka" });
    }

    const [result] = await db.query(
      "INSERT INTO motors (user_id, name, type) VALUES (?, ?, ?)",
      [req.user.id, name, type],
    );
    res.status(201).json({ id: result.insertId, name, type });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Ubah motor
app.put("/api/motors/:id", auth, async (req, res) => {
  try {
    const name = (req.body.name || "").trim();
    const type = parseInt(req.body.type, 10);

    if (!name) {
      return res.status(400).json({ message: "Nama motor wajib diisi" });
    }
    if (name.length > 60) {
      return res.status(400).json({ message: "Nama motor maksimal 60 karakter" });
    }
    if (!Number.isInteger(type) || type < 0 || type > 65535) {
      return res.status(400).json({ message: "Tipe motor harus berupa angka" });
    }

    const [result] = await db.query(
      "UPDATE motors SET name = ?, type = ? WHERE id = ?",
      [name, type, req.params.id],
    );
    if (result.affectedRows === 0) {
      return res.status(404).json({ message: "Motor tidak ditemukan" });
    }
    res.json({ message: "Motor berhasil diubah" });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Hapus motor
app.delete("/api/motors/:id", auth, async (req, res) => {
  try {
    const [result] = await db.query(
      "DELETE FROM motors WHERE id = ?",
      [req.params.id],
    );
    if (result.affectedRows === 0) {
      return res.status(404).json({ message: "Motor tidak ditemukan" });
    }
    res.json({ message: "Motor berhasil dihapus" });
  } catch (e) {
    // motor masih dipakai oleh tabel lain (mis. sessions) lewat foreign key
    if (e.code === "ER_ROW_IS_REFERENCED_2") {
      return res
        .status(409)
        .json({ message: "Motor tidak bisa dihapus karena masih dipakai data sesi" });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// ================= KELOLA AKUN MEKANIK (khusus owner) =================
function requireOwner(req, res, next) {
  if (req.user.role !== "owner") {
    return res.status(403).json({ message: "Hanya owner yang boleh mengakses" });
  }
  next();
}

// Daftar semua akun mekanik
app.get("/api/accounts", auth, requireOwner, async (req, res) => {
  try {
    const [rows] = await db.query(
      "SELECT id, name, username, is_active FROM users WHERE role = 'mekanik' ORDER BY id",
    );
    res.json(
      rows.map((r) => ({
        id: r.id,
        name: r.name,
        username: r.username,
        active: Boolean(r.is_active),
      })),
    );
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Tambah akun mekanik
app.post("/api/accounts", auth, requireOwner, async (req, res) => {
  try {
    const name = (req.body.name || "").trim();
    const username = (req.body.username || "").trim();
    const password = req.body.password || "";

    if (!name || !username || !password) {
      return res
        .status(400)
        .json({ message: "Nama, username, dan password wajib diisi" });
    }
    if (name.length > 45) {
      return res.status(400).json({ message: "Nama maksimal 45 karakter" });
    }
    if (username.length > 50) {
      return res.status(400).json({ message: "Username maksimal 50 karakter" });
    }
    if (password.length < 6) {
      return res.status(400).json({ message: "Password minimal 6 karakter" });
    }

    const hash = await bcrypt.hash(password, 10);
    const [result] = await db.query(
      "INSERT INTO users (name, username, password_hash, role, is_active) VALUES (?, ?, ?, 'mekanik', 1)",
      [name, username, hash],
    );
    res.status(201).json({
      id: result.insertId,
      name,
      username,
      active: true,
    });
  } catch (e) {
    if (e.code === "ER_DUP_ENTRY") {
      return res.status(409).json({ message: "Username sudah dipakai" });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Ubah nama dan username akun mekanik
app.put("/api/accounts/:id", auth, requireOwner, async (req, res) => {
  try {
    const name = (req.body.name || "").trim();
    const username = (req.body.username || "").trim();

    if (!name || !username) {
      return res.status(400).json({ message: "Nama dan username wajib diisi" });
    }
    if (name.length > 45) {
      return res.status(400).json({ message: "Nama maksimal 45 karakter" });
    }
    if (username.length > 50) {
      return res.status(400).json({ message: "Username maksimal 50 karakter" });
    }

    const [result] = await db.query(
      "UPDATE users SET name = ?, username = ? WHERE id = ? AND role = 'mekanik'",
      [name, username, req.params.id],
    );
    if (result.affectedRows === 0) {
      return res.status(404).json({ message: "Akun tidak ditemukan" });
    }
    res.json({ message: "Akun berhasil diubah", name, username });
  } catch (e) {
    if (e.code === "ER_DUP_ENTRY") {
      return res.status(409).json({ message: "Username sudah dipakai" });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Aktifkan / nonaktifkan akun mekanik
app.put("/api/accounts/:id/active", auth, requireOwner, async (req, res) => {
  try {
    const active = req.body.active ? 1 : 0;
    const [result] = await db.query(
      "UPDATE users SET is_active = ? WHERE id = ? AND role = 'mekanik'",
      [active, req.params.id],
    );
    if (result.affectedRows === 0) {
      return res.status(404).json({ message: "Akun tidak ditemukan" });
    }
    res.json({ message: "Status akun diperbarui", active: Boolean(active) });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Ganti password akun mekanik (wajib password lama yang benar)
app.put("/api/accounts/:id/password", auth, requireOwner, async (req, res) => {
  try {
    const oldPassword = req.body.oldPassword || "";
    const password = req.body.password || "";

    if (!oldPassword) {
      return res.status(400).json({ message: "Password lama wajib diisi" });
    }
    if (password.length < 6) {
      return res.status(400).json({ message: "Password baru minimal 6 karakter" });
    }

    const [rows] = await db.query(
      "SELECT password_hash FROM users WHERE id = ? AND role = 'mekanik'",
      [req.params.id],
    );
    if (rows.length === 0) {
      return res.status(404).json({ message: "Akun tidak ditemukan" });
    }

    const oldOk = await bcrypt.compare(oldPassword, rows[0].password_hash);
    if (!oldOk) {
      return res.status(400).json({ message: "Password lama salah" });
    }

    const hash = await bcrypt.hash(password, 10);
    await db.query(
      "UPDATE users SET password_hash = ? WHERE id = ? AND role = 'mekanik'",
      [hash, req.params.id],
    );
    res.json({ message: "Password berhasil diganti" });
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// HAPUS PERMANEN akun mekanik beserta riwayat sesinya.
// - sessions.user_id (NOT NULL + foreign key) -> sesi milik akun ikut dihapus,
//   begitu juga baris tabel lain yang menunjuk ke sesi tersebut (mis. telemetry).
// - motors.user_id hanya pencatat penambah -> motor dipindahkan ke owner yang
//   menghapus supaya data motor tetap ada.
// Semua dalam satu transaksi: kalau ada yang gagal, tidak ada yang berubah.
app.delete("/api/accounts/:id", auth, requireOwner, async (req, res) => {
  const id = req.params.id;
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [found] = await conn.query(
      "SELECT id FROM users WHERE id = ? AND role = 'mekanik'",
      [id],
    );
    if (found.length === 0) {
      await conn.rollback();
      return res.status(404).json({ message: "Akun tidak ditemukan" });
    }

    // Cari semua tabel yang punya foreign key ke sessions, lalu hapus
    // baris-barisnya yang terkait dengan sesi milik akun ini.
    const [refs] = await conn.query(
      `SELECT TABLE_NAME AS t, COLUMN_NAME AS c
         FROM information_schema.KEY_COLUMN_USAGE
        WHERE TABLE_SCHEMA = DATABASE()
          AND REFERENCED_TABLE_NAME = 'sessions'
          AND REFERENCED_COLUMN_NAME = 'id'`,
    );
    for (const { t, c } of refs) {
      await conn.query(
        `DELETE FROM \`${t}\` WHERE \`${c}\` IN (SELECT id FROM sessions WHERE user_id = ?)`,
        [id],
      );
    }

    await conn.query("DELETE FROM sessions WHERE user_id = ?", [id]);
    await conn.query("UPDATE motors SET user_id = ? WHERE user_id = ?", [
      req.user.id,
      id,
    ]);
    await conn.query("DELETE FROM users WHERE id = ? AND role = 'mekanik'", [
      id,
    ]);

    await conn.commit();
    res.json({ message: "Akun berhasil dihapus" });
  } catch (e) {
    await conn.rollback().catch(() => {});
    if (e.code === "ER_ROW_IS_REFERENCED_2") {
      return res.status(409).json({
        message:
          "Akun tidak bisa dihapus karena masih dipakai data lain. Nonaktifkan saja.",
      });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  } finally {
    conn.release();
  }
});

// ================= SESI REKAMAN TELEMETRI =================
// Aplikasi membuat sesi lebih dulu (client_uuid), lalu mengirimnya ke sini.
// Mengirim ulang sesi yang sama aman: tidak akan tersimpan dobel.
const clamp = (v, min, max) => Math.min(max, Math.max(min, v));
const toInt = (v, min, max, def = null) => {
  if (v === null || v === undefined || v === "") return def;
  const n = Number(v);
  return Number.isFinite(n) ? clamp(Math.round(n), min, max) : def;
};
const toDec = (v, def = null) => {
  if (v === null || v === undefined || v === "") return def;
  const n = Number(v);
  return Number.isFinite(n) ? clamp(Math.round(n * 10) / 10, -999.9, 999.9) : def;
};

app.post("/api/sessions", auth, async (req, res) => {
  const conn = await db.getConnection();
  try {
    const { clientUuid, motorId, startedAt, endedAt, elapsedSeconds, samples } =
      req.body;

    if (!/^[0-9a-fA-F-]{36}$/.test(String(clientUuid || ""))) {
      return res.status(400).json({ message: "ID sesi tidak valid" });
    }
    const motor = parseInt(motorId, 10);
    if (!Number.isInteger(motor)) {
      return res.status(400).json({ message: "Motor tidak valid" });
    }
    const started = new Date(startedAt);
    const ended = new Date(endedAt);
    if (isNaN(started) || isNaN(ended) || ended < started) {
      return res.status(400).json({ message: "Waktu sesi tidak valid" });
    }
    const elapsed = Number(elapsedSeconds);
    if (!Number.isFinite(elapsed) || elapsed < 0 || elapsed > 999999) {
      return res.status(400).json({ message: "Durasi sesi tidak valid" });
    }
    if (!Array.isArray(samples) || samples.length > 100000) {
      return res.status(400).json({ message: "Data sampel tidak valid" });
    }

    // Sesi yang sama sudah pernah dikirim -> kembalikan yang sudah ada
    const [dup] = await conn.query(
      "SELECT id, user_id FROM sessions WHERE client_uuid = ?",
      [clientUuid],
    );
    if (dup.length > 0) {
      if (dup[0].user_id !== req.user.id) {
        return res.status(409).json({ message: "ID sesi sudah dipakai" });
      }
      return res.json({
        message: "Sesi sudah tersimpan",
        id: dup[0].id,
        duplicate: true,
      });
    }

    const [motors] = await conn.query("SELECT id FROM motors WHERE id = ?", [
      motor,
    ]);
    if (motors.length === 0) {
      return res.status(404).json({ message: "Motor tidak ditemukan" });
    }

    await conn.beginTransaction();

    const [result] = await conn.query(
      "INSERT INTO sessions (client_uuid, user_id, motor_id, started_at, ended_at, elapsed_time) VALUES (?, ?, ?, ?, ?, ?)",
      [clientUuid, req.user.id, motor, started, ended, elapsed],
    );
    const sessionId = result.insertId;

    const rows = samples.map((x, i) => {
      const s = x || {};
      return [
        sessionId,
        toInt(s.timeMs, 0, 4294967295, (i + 1) * 1000),
        toInt(s.rpm, 0, 65535, 0),
        toDec(s.speed),
        toInt(s.tps, -128, 127, 0),
        toDec(s.afr),
        toDec(s.batteryVoltage),
        toInt(s.iat, -32768, 32767),
        toInt(s.ect, -32768, 32767),
        toDec(s.ignitionAngle),
        toInt(s.baseMap, -32768, 32767),
      ];
    });

    for (let i = 0; i < rows.length; i += 1000) {
      await conn.query(
        "INSERT INTO telemetry (session_id, time_ms, rpm, speed, tps, afr, battery_voltage, iat, ect, ignition_angle, base_map) VALUES ?",
        [rows.slice(i, i + 1000)],
      );
    }

    await conn.commit();
    res.status(201).json({
      message: "Sesi berhasil disimpan",
      id: sessionId,
      samples: rows.length,
    });
  } catch (e) {
    await conn.rollback().catch(() => {});
    if (e.code === "ER_DUP_ENTRY") {
      return res.status(409).json({ message: "Sesi sudah tersimpan" });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  } finally {
    conn.release();
  }
});

// Daftar sesi: owner melihat semua sesi, mekanik hanya sesinya sendiri.
// Dibagi per halaman (maksimal 5 sesi per request) supaya tetap ringan
// walaupun data sudah banyak.
//
// Query (semua opsional):
//   limit    jumlah per halaman (maks 5)
//   offset   lewati sekian sesi (untuk "muat lebih banyak")
//   motorId  filter kendaraan
//   userId   filter mekanik (khusus owner)
//   from     awal rentang waktu, inklusif, format ISO (mis. 2026-11-18T17:00:00Z)
//   to       akhir rentang waktu, eksklusif, format ISO
// Kirim from/to sebagai ISO supaya batas hari mengikuti zona waktu pengguna.
// Jumlah seluruh sesi yang cocok dikirim lewat header X-Total-Count.
const MAX_PAGE_SIZE = 5;

app.get("/api/sessions", auth, async (req, res) => {
  try {
    const isOwner = req.user.role === "owner";
    const limit = clamp(
      parseInt(req.query.limit, 10) || MAX_PAGE_SIZE,
      1,
      MAX_PAGE_SIZE,
    );
    const offset = Math.max(parseInt(req.query.offset, 10) || 0, 0);

    const where = [];
    const params = [];

    if (!isOwner) {
      where.push("s.user_id = ?");
      params.push(req.user.id);
    } else {
      // Owner boleh menyaring berdasarkan mekanik: ?userId=5
      const userId = parseInt(req.query.userId, 10);
      if (Number.isInteger(userId)) {
        where.push("s.user_id = ?");
        params.push(userId);
      }
    }

    const motorId = parseInt(req.query.motorId, 10);
    if (Number.isInteger(motorId)) {
      where.push("s.motor_id = ?");
      params.push(motorId);
    }

    for (const [key, sql] of [
      ["from", "s.started_at >= ?"],
      ["to", "s.started_at < ?"],
    ]) {
      if (req.query[key]) {
        const d = new Date(req.query[key]);
        if (isNaN(d)) {
          return res.status(400).json({ message: `Parameter ${key} tidak valid` });
        }
        where.push(sql);
        params.push(d);
      }
    }

    const whereSql = where.length ? "WHERE " + where.join(" AND ") : "";

    // 1) Ambil satu halaman sesi saja
    const [rows] = await db.query(
      `SELECT s.id, s.client_uuid, s.started_at, s.ended_at, s.elapsed_time,
              m.name AS motor_name,
              u.name AS mechanic_name, u.username AS mechanic_username
         FROM sessions s
         JOIN motors m ON m.id = s.motor_id
         JOIN users u ON u.id = s.user_id
        ${whereSql}
        ORDER BY s.started_at DESC, s.id DESC
        LIMIT ? OFFSET ?`,
      [...params, limit, offset],
    );

    // 2) Hitung ringkasan telemetri hanya untuk sesi di halaman ini
    //    (bukan seluruh tabel telemetry), jadi tetap cepat saat data besar.
    const stats = {};
    if (rows.length > 0) {
      const [agg] = await db.query(
        `SELECT session_id,
                MAX(rpm) AS max_rpm, AVG(rpm) AS avg_rpm,
                MAX(speed) AS max_speed,
                AVG(afr) AS avg_afr, MAX(ect) AS max_ect,
                MIN(battery_voltage) AS min_battery
           FROM telemetry
          WHERE session_id IN (?)
          GROUP BY session_id`,
        [rows.map((r) => r.id)],
      );
      for (const a of agg) stats[a.session_id] = a;
    }

    // 3) Total seluruh sesi yang cocok dengan filter
    const [[{ total }]] = await db.query(
      `SELECT COUNT(*) AS total FROM sessions s ${whereSql}`,
      params,
    );
    res.set("X-Total-Count", String(total));

    const num = (v) => (v === null || v === undefined ? 0 : Number(v));
    res.json(
      rows.map((r) => {
        const t = stats[r.id] || {};
        return {
          clientUuid: r.client_uuid,
          motorName: r.motor_name,
          mechanicName: r.mechanic_name || r.mechanic_username,
          startedAt: r.started_at,
          endedAt: r.ended_at,
          elapsedSeconds: num(r.elapsed_time),
          maxRpm: num(t.max_rpm),
          avgRpm: num(t.avg_rpm),
          maxSpeed: num(t.max_speed),
          avgAfr: num(t.avg_afr),
          maxEct: num(t.max_ect),
          minBattery: num(t.min_battery),
        };
      }),
    );
  } catch (e) {
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  }
});

// Hapus sesi beserta data telemetrinya.
// Owner boleh menghapus sesi siapa pun, mekanik hanya sesinya sendiri.
app.delete("/api/sessions/:uuid", auth, async (req, res) => {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      "SELECT id, user_id FROM sessions WHERE client_uuid = ?",
      [req.params.uuid],
    );
    if (rows.length === 0) {
      await conn.rollback();
      return res.status(404).json({ message: "Sesi tidak ditemukan" });
    }
    if (req.user.role !== "owner" && rows[0].user_id !== req.user.id) {
      await conn.rollback();
      return res
        .status(403)
        .json({ message: "Tidak boleh menghapus sesi milik orang lain" });
    }

    await conn.query("DELETE FROM telemetry WHERE session_id = ?", [rows[0].id]);
    await conn.query("DELETE FROM sessions WHERE id = ?", [rows[0].id]);

    await conn.commit();
    res.json({ message: "Sesi berhasil dihapus" });
  } catch (e) {
    await conn.rollback().catch(() => {});
    if (e.code === "ER_ROW_IS_REFERENCED_2") {
      return res.status(409).json({
        message: "Sesi tidak bisa dihapus karena masih dipakai data lain",
      });
    }
    console.error(e);
    res.status(500).json({ message: "Kesalahan server" });
  } finally {
    conn.release();
  }
});

app.listen(process.env.PORT, "0.0.0.0", () =>
  console.log("API jalan di port " + process.env.PORT),
);