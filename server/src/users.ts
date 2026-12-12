// Users and sessions. Accounts are made only from the server CLI; passwords use argon2id (Bun.password).

import { newId } from "@tabula/shared";
import { client as sql } from "./db.ts";
import { seedUser } from "./seed.ts";

export interface User {
  id: string;
  email: string;
  must_change_password: boolean;
  created_at: Date;
  last_seen_at: Date | null;
}

export interface SessionRow {
  id: string;
  user_id: string;
  device_name: string;
  platform: string;
  created_at: Date;
  last_used_at: Date;
}

export const MIN_PASSWORD = 12;
export const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export const normaliseEmail = (e: string) => e.trim().toLowerCase();
export const hashPassword = (pw: string) => Bun.password.hash(pw, { algorithm: "argon2id" });
export const verifyPassword = (pw: string, hash: string) => Bun.password.verify(pw, hash);

/** Readable starting password: four groups of letters and digits. */
export function generatePassword(): string {
  const alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  const chars = Array.from(bytes, (b) => alphabet[b % alphabet.length]);
  return [0, 4, 8, 12].map((i) => chars.slice(i, i + 4).join("")).join("-");
}

const randomToken = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
export const hashToken = (token: string) => new Bun.CryptoHasher("sha256").update(token).digest("hex");

export async function findUser(email: string): Promise<(User & { password_hash: string }) | undefined> {
  const [u] = await sql`SELECT * FROM users WHERE email = ${normaliseEmail(email)}`;
  return u;
}

/** Creates the user with a starting password and the starter categories. */
export async function createUser(email: string, password = generatePassword()): Promise<{ user: User; password: string }> {
  const hash = await hashPassword(password);
  const user = await sql.begin(async (tx) => {
    const [u] = await tx`
      INSERT INTO users (id, email, password_hash, must_change_password)
      VALUES (${newId()}, ${normaliseEmail(email)}, ${hash}, TRUE)
      RETURNING id, email, must_change_password, created_at, last_seen_at`;
    return u as User;
  });
  await seedUser(user.id);
  return { user, password };
}

/** New starting password, ends all sessions, must change again. */
export async function resetPassword(email: string): Promise<string | null> {
  const password = generatePassword();
  const hash = await hashPassword(password);
  return sql.begin(async (tx) => {
    const [u] = await tx`
      UPDATE users SET password_hash = ${hash}, must_change_password = TRUE
      WHERE email = ${normaliseEmail(email)} RETURNING id`;
    if (!u) return null;
    await tx`DELETE FROM sessions WHERE user_id = ${u.id}`;
    await tx`DELETE FROM mcp_keys WHERE user_id = ${u.id}`;
    return password;
  });
}

export async function listUsers(): Promise<User[]> {
  return sql`SELECT id, email, must_change_password, created_at, last_seen_at FROM users ORDER BY email`;
}

/** Deletes the user and all their data (every table cascades from users). */
export async function removeUser(email: string): Promise<boolean> {
  const rows = await sql`DELETE FROM users WHERE email = ${normaliseEmail(email)} RETURNING id`;
  return rows.length > 0;
}

export async function changePassword(userId: string, newPassword: string, keepSession?: string): Promise<void> {
  const hash = await hashPassword(newPassword);
  await sql.begin(async (tx) => {
    await tx`UPDATE users SET password_hash = ${hash}, must_change_password = FALSE WHERE id = ${userId}`;
    if (keepSession) await tx`DELETE FROM sessions WHERE user_id = ${userId} AND id <> ${keepSession}`;
  });
}

export async function createSession(userId: string, deviceName: string, platform: string): Promise<{ token: string; session: SessionRow }> {
  const token = randomToken();
  const [session] = await sql`
    INSERT INTO sessions (id, user_id, token_hash, device_name, platform)
    VALUES (${newId()}, ${userId}, ${hashToken(token)}, ${deviceName.slice(0, 80)}, ${platform.slice(0, 20)})
    RETURNING id, user_id, device_name, platform, created_at, last_used_at`;
  await sql`UPDATE users SET last_seen_at = now() WHERE id = ${userId}`;
  return { token, session };
}

export async function sessionFromToken(token: string): Promise<{ session: SessionRow; user: User } | null> {
  const [row] = await sql`
    SELECT s.id AS session_id, s.device_name, s.platform, s.created_at AS s_created, s.last_used_at,
           u.id, u.email, u.must_change_password, u.created_at, u.last_seen_at
    FROM sessions s JOIN users u ON u.id = s.user_id
    WHERE s.token_hash = ${hashToken(token)}`;
  if (!row) return null;
  if (Date.now() - new Date(row.last_used_at).getTime() > 60_000) {
    await sql`UPDATE sessions SET last_used_at = now() WHERE id = ${row.session_id}`;
    await sql`UPDATE users SET last_seen_at = now() WHERE id = ${row.id}`;
  }
  return {
    session: { id: row.session_id, user_id: row.id, device_name: row.device_name, platform: row.platform, created_at: row.s_created, last_used_at: row.last_used_at },
    user: { id: row.id, email: row.email, must_change_password: row.must_change_password, created_at: row.created_at, last_seen_at: row.last_seen_at },
  };
}

export async function listSessions(userId: string): Promise<SessionRow[]> {
  return sql`SELECT id, user_id, device_name, platform, created_at, last_used_at FROM sessions WHERE user_id = ${userId} ORDER BY last_used_at DESC`;
}

export async function deleteSession(userId: string, id: string): Promise<boolean> {
  const rows = await sql`DELETE FROM sessions WHERE user_id = ${userId} AND id = ${id} RETURNING id`;
  return rows.length > 0;
}
