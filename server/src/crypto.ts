// AES-256-GCM for secrets stored in the database (assistant keys). Key: SECRET_KEY, 32 bytes as base64
// or hex. Generate one with: bun -e "console.log(crypto.getRandomValues(new Uint8Array(32)).toBase64())"

let key: CryptoKey | null = null;

function keyBytes(): Uint8Array<ArrayBuffer> {
  const raw = process.env.SECRET_KEY;
  if (!raw) throw new Error("SECRET_KEY is not set");
  const bytes = /^[0-9a-f]{64}$/i.test(raw) ? Buffer.from(raw, "hex") : Buffer.from(raw, "base64");
  if (bytes.length !== 32) throw new Error("SECRET_KEY must be 32 bytes (base64 or hex)");
  return Uint8Array.from(bytes);
}

export function hasSecretKey(): boolean {
  try {
    keyBytes();
    return true;
  } catch {
    return false;
  }
}

async function getKey(): Promise<CryptoKey> {
  key ??= await crypto.subtle.importKey("raw", keyBytes(), "AES-GCM", false, ["encrypt", "decrypt"]);
  return key;
}

/** "v1.<iv>.<ciphertext>" in base64url. */
export async function encrypt(plain: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, await getKey(), new TextEncoder().encode(plain));
  return `v1.${Buffer.from(iv).toString("base64url")}.${Buffer.from(ct).toString("base64url")}`;
}

export async function decrypt(box: string): Promise<string> {
  const [v, iv, ct] = box.split(".");
  if (v !== "v1" || !iv || !ct) throw new Error("Unknown secret format");
  const pt = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: Buffer.from(iv, "base64url") },
    await getKey(),
    Buffer.from(ct, "base64url"),
  );
  return new TextDecoder().decode(pt);
}
