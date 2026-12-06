// Embeds rules/*.json in the Flutter app (app/lib/shared/inbound/rules_data.g.dart), so the phone can read
// payments itself in private mode. Run by `bun run gen`; cases.test.ts fails when the copy is stale.

import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { loadRules } from "./rules.ts";

export const DART_RULES = join(import.meta.dir, "..", "..", "..", "app", "lib", "shared", "inbound", "rules_data.g.dart");

export function dartRules(): string {
  const json = JSON.stringify(loadRules(), null, 1);
  if (json.includes("'''")) throw new Error("rules contain ''' and cannot be embedded in a Dart raw string");
  return `// GENERATED from rules/*.json by server/src/inbound/gen-dart.ts (bun run gen). Do not edit.

const rulesJson = r'''
${json}
''';
`;
}

if (import.meta.main) {
  writeFileSync(DART_RULES, dartRules());
  console.log(`wrote ${DART_RULES}`);
}
