// Receipts and other uploads. Bytes in FILES_DIR/<id>; only the owner can read them.

import { Hono } from "hono";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { newId } from "@tabula/shared";
import type { Env } from "./app.ts";
import { client as sql } from "./db.ts";

export const FILES_DIR = process.env.FILES_DIR ?? join(import.meta.dir, "..", "..", ".data", "files");
const MAX = 15 * 1024 * 1024;
const ALLOWED = /^(image\/(jpeg|png|webp|heic|heif)|application\/pdf)$/;

export function fileRoutes() {
  const r = new Hono<Env>();

  r.post("/files", async (c) => {
    const form = await c.req.formData().catch(() => null);
    const file = form?.get("file");
    if (!(file instanceof File)) return c.json({ error: "Send a file field" }, 400);
    if (file.size > MAX) return c.json({ error: "Files can be up to 15 MB." }, 413);
    if (!ALLOWED.test(file.type)) return c.json({ error: "Photos (JPEG, PNG, WebP, HEIC) or PDFs only." }, 415);
    mkdirSync(FILES_DIR, { recursive: true });
    const id = newId();
    await Bun.write(join(FILES_DIR, id), file);
    await sql`INSERT INTO files (id, user_id, name, mime, size) VALUES (${id}, ${c.get("user").id}, ${file.name.slice(0, 200)}, ${file.type}, ${file.size})`;
    return c.json({ id, name: file.name, mime: file.type, size: file.size });
  });

  r.get("/files/:id", async (c) => {
    const [f] = await sql`SELECT * FROM files WHERE id = ${c.req.param("id")} AND user_id = ${c.get("user").id}`;
    if (!f) return c.json({ error: "Not found" }, 404);
    const bytes = Bun.file(join(FILES_DIR, f.id));
    if (!(await bytes.exists())) return c.json({ error: "Missing on disk" }, 410);
    return new Response(bytes, {
      headers: {
        "content-type": f.mime,
        "content-disposition": `inline; filename="${encodeURIComponent(f.name)}"`,
        "cache-control": "private, max-age=3600",
      },
    });
  });

  r.delete("/files/:id", async (c) => {
    const [f] = await sql`DELETE FROM files WHERE id = ${c.req.param("id")} AND user_id = ${c.get("user").id} RETURNING id`;
    if (!f) return c.json({ error: "Not found" }, 404);
    await Bun.file(join(FILES_DIR, f.id)).delete().catch(() => {});
    return c.json({ ok: true });
  });

  return r;
}
