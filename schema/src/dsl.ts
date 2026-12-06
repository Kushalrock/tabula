// A tiny field DSL. Every synced entity is described once here; the server tables, the TypeScript
// types, the runtime validator and the Dart classes are all derived from it.

export type FieldKind = "text" | "int" | "money" | "bool" | "enum" | "date" | "ref" | "tags" | "decimal" | "currency";

export interface Field<K extends FieldKind = FieldKind, T = unknown, O extends boolean = boolean> {
  kind: K;
  optional: O;
  values?: readonly string[];
  ref?: string;
  /** Phantom type carrier, never set. */
  _t?: T;
}

type Builder<K extends FieldKind, T> = Field<K, T, false> & { opt(): Field<K, T, true> };

function f<K extends FieldKind, T>(kind: K, extra: Partial<Field> = {}): Builder<K, T> {
  const base = { kind, optional: false, ...extra } as Field<K, T, false>;
  return {
    ...base,
    opt: () => ({ ...base, optional: true }) as Field<K, T, true>,
  };
}

export const t = {
  text: () => f<"text", string>("text"),
  int: () => f<"int", number>("int"),
  /** Integer minor units (₹1,240.50 = 124050). Never a float. */
  money: () => f<"money", number>("money"),
  bool: () => f<"bool", boolean>("bool"),
  enumOf: <const V extends readonly string[]>(values: V) => f<"enum", V[number]>("enum", { values }),
  /** Calendar date, YYYY-MM-DD. */
  date: () => f<"date", string>("date"),
  /** Id of another entity. */
  ref: (entity: string) => f<"ref", string>("ref", { ref: entity }),
  tags: () => f<"tags", string[]>("tags"),
  /** Exact decimal kept as a string (exchange rates). */
  decimal: () => f<"decimal", string>("decimal"),
  /** ISO 4217 code, upper case. */
  currency: () => f<"currency", string>("currency"),
};

export type EntityDef = { fields: Record<string, Field> };

type FieldValue<F> = F extends Field<FieldKind, infer T, infer O> ? (O extends true ? T | null : T) : never;

/** Every synced record carries these. `updated_at` is a hybrid logical clock string. */
export interface SyncMeta {
  id: string;
  updated_at: string;
  deleted: boolean;
}

type OptKeys<F> = { [K in keyof F]: F[K] extends Field<FieldKind, unknown, true> ? K : never }[keyof F];

/** Optional fields may be missing (older records) or null. */
export type RecordOf<E extends EntityDef> = SyncMeta & {
  -readonly [K in Exclude<keyof E["fields"], OptKeys<E["fields"]>>]: FieldValue<E["fields"][K]>;
} & {
  -readonly [K in OptKeys<E["fields"]>]?: FieldValue<E["fields"][K]>;
};
