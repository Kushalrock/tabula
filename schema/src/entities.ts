import { t, type EntityDef, type RecordOf } from "./dsl.ts";

export const ACCOUNT_KINDS = ["bank", "cash", "upi_wallet", "foreign_cash", "credit_card", "loan", "investment"] as const;
export const ENTRY_KINDS = ["expense", "income", "transfer", "card_payment", "refund", "settlement", "emi"] as const;
export const DIRECTIONS = ["expense", "income"] as const;
export const GROUPINGS = ["indian", "international"] as const;
export const DETECTION_SOURCES = ["sms", "notification", "email", "statement"] as const;
export const DETECTION_STATUSES = ["pending", "accepted", "dismissed"] as const;
export const ENTRY_SOURCES = ["keypad", "quick_add", "web", "sms", "notification", "email", "statement", "import", "auto"] as const;
/** forgave = I wrote off what they owed me (a loss); forgiven = they let me off what I owed. Neither moves an account. */
export const IOU_KINDS = ["lent", "borrowed", "settle_received", "settle_paid", "forgave", "forgiven"] as const;
export const EVENT_KINDS = ["trip", "occasion"] as const;
export const REPEATS = ["none", "monthly", "quarterly", "yearly"] as const;
export const GOAL_KINDS = ["envelope", "wish"] as const;
export const SUB_STATUSES = ["active", "ignored", "cancelled"] as const;
export const ASSISTANT_SCOPES = ["totals", "merchants", "everything"] as const;
/** emi = fixed monthly for a known number of months; open = no fixed end (you say what's left). */
export const OWED_KINDS = ["emi", "open"] as const;
/** fixed = same amount every month (forced, like a SIP); choice = when you decide. */
export const INVEST_MODES = ["fixed", "choice"] as const;
/** What an entry pays towards (or receives for). */
/** full = the whole money picture; splits = only trips and splitting with friends (Splitwise-like). */
export const APP_MODES = ["full", "splits"] as const;
export const FOR_KINDS = ["lineup", "owed", "investment", "goal", "planned"] as const;
/** auto = charges itself; prepaid = renewed by choice; runs_out = estimated, no fixed validity; bill = yearly/fixed-date bill. */
export const LINEUP_KINDS = ["auto", "prepaid", "runs_out", "bill"] as const;

/**
 * Every synced entity. Fields added to an existing entity must be `.opt()` so older records and
 * older app versions stay valid. After changing this file run `bun run gen` (Dart types) and
 * `cd server && bunx drizzle-kit generate --name <change>` (Postgres migration).
 */
export const entities = {
  /** Where money sits. */
  account: {
    fields: {
      name: t.text(),
      /** Word used in quick add ("hdfc", "cash"). Lower case, unique per user. */
      nickname: t.text().opt(),
      kind: t.enumOf(ACCOUNT_KINDS),
      currency: t.currency(),
      opening_balance: t.money(),
      /** Ink colour for the account card. */
      colour: t.text().opt(),
      /** Last four digits, used to match messages. */
      last4: t.text().opt(),
      archived: t.bool(),
      sort: t.int(),
      /** Credit cards. */
      credit_limit: t.money().opt(),
      /** Day of month the statement is made (cards). */
      bill_day: t.int().opt(),
      /** Day of month the bill is due (cards). */
      due_day: t.int().opt(),
      /** Never let it go below this; never counted as free. */
      min_balance: t.money().opt(),
    },
  },
  category: {
    fields: {
      name: t.text(),
      direction: t.enumOf(DIRECTIONS),
      /** Words in a note that suggest this category ("swiggy", "uber"). */
      keywords: t.tags(),
      archived: t.bool(),
      sort: t.int(),
    },
  },
  entry: {
    fields: {
      kind: t.enumOf(ENTRY_KINDS),
      amount: t.money(),
      currency: t.currency(),
      /** Value in the user's base currency at entry time. */
      base_amount: t.money(),
      /** Rate used: 1 unit of `currency` in base currency. "1" when the same, "0" while pending. */
      rate: t.decimal(),
      account_id: t.ref("account"),
      /** Other side of a transfer or card payment. */
      to_account_id: t.ref("account").opt(),
      /** Amount that arrived on the other side when currencies differ (buying foreign cash). */
      to_amount: t.money().opt(),
      category_id: t.ref("category").opt(),
      note: t.text(),
      merchant: t.text().opt(),
      date: t.date(),
      tags: t.tags(),
      source: t.enumOf(ENTRY_SOURCES),
      /** Trip or occasion. */
      event_id: t.ref("event").opt(),
      /** True when a trip entry was "just me". */
      just_me: t.bool().opt(),
      /** Bank markup and fees on a foreign card charge, base-currency minor units. */
      fee: t.money().opt(),
      /** Refund → original purchase; reimbursement → reimbursable expense; EMI → purchase. */
      link_id: t.ref("entry").opt(),
      /** What this pays towards: a Lineup item, owed item, investment, goal or planned item. */
      for_kind: t.enumOf(FOR_KINDS).opt(),
      for_id: t.text().opt(),
      /** Loan payments: interest the lender added (new left − (old left − paid)). */
      interest: t.money().opt(),
      /** Income that won't repeat (gift, refund, sale): kept out of "usual income". */
      one_off: t.bool().opt(),
      /** A friend paid the whole bill: it never touches your accounts; shares say who owes what. */
      paid_by: t.ref("person").opt(),
      /** Owed / fixed investment payments: how many monthly instalments this covers (default 1). */
      covers: t.int().opt(),
      /** Client, employer or counterparty. */
      source_id: t.ref("source").opt(),
      /** Uploaded receipt file id. */
      receipt_id: t.text().opt(),
      warranty_until: t.date().opt(),
    },
  },
  /** One person's part of a split entry. `person_id` null = me. Owed + paid per person. */
  share: {
    fields: {
      entry_id: t.ref("entry"),
      person_id: t.ref("person").opt(),
      owed: t.money(),
      paid: t.money(),
    },
  },
  /** A friend: a server user (by email) or just a name. */
  person: {
    fields: {
      name: t.text(),
      email: t.text().opt(),
      upi_id: t.text().opt(),
      archived: t.bool(),
    },
  },
  group: {
    fields: {
      name: t.text(),
      member_ids: t.tags(),
      archived: t.bool(),
    },
  },
  /** IOUs without an expense, and settlements. Positive balance = they owe me. */
  iou: {
    fields: {
      person_id: t.ref("person"),
      kind: t.enumOf(IOU_KINDS),
      amount: t.money(),
      currency: t.currency(),
      date: t.date(),
      note: t.text(),
      account_id: t.ref("account").opt(),
      event_id: t.ref("event").opt(),
    },
  },
  /** A trip or occasion with members and a budget. */
  event: {
    fields: {
      name: t.text(),
      kind: t.enumOf(EVENT_KINDS),
      start: t.date(),
      end: t.date().opt(),
      budget: t.money().opt(),
      currency: t.currency(),
      member_ids: t.tags(),
      /** Agreed rate for settling, units of base per 1 unit of `currency`. */
      trip_rate: t.decimal().opt(),
      colour: t.text(),
      settled: t.bool(),
      archived: t.bool(),
    },
  },
  /** A future in or out: rent, a planned prepayment, a client payment. */
  planned: {
    fields: {
      name: t.text(),
      direction: t.enumOf(DIRECTIONS),
      amount: t.money(),
      currency: t.currency(),
      /** Next date. */
      date: t.date(),
      repeat: t.enumOf(REPEATS),
      account_id: t.ref("account").opt(),
      category_id: t.ref("category").opt(),
      source_id: t.ref("source").opt(),
      active: t.bool(),
      /** Income only: counted in Free to spend only when sure. Null = sure. */
      sure: t.bool().opt(),
    },
  },
  /** Where income comes from or a named counterparty; can be recurring with an expected amount and day. */
  source: {
    fields: {
      name: t.text(),
      direction: t.enumOf(DIRECTIONS),
      expected: t.money().opt(),
      day: t.int().opt(),
      grace_days: t.int(),
      recurring: t.bool(),
      /** Words that identify it in notes and messages. */
      keywords: t.tags(),
      archived: t.bool(),
      /** One month's change ("YYYY-MM"): with `override_date` it moved there; without, it won't come that month. */
      override_month: t.text().opt(),
      override_date: t.date().opt(),
    },
  },
  goal: {
    fields: {
      kind: t.enumOf(GOAL_KINDS),
      name: t.text(),
      target: t.money(),
      currency: t.currency(),
      by_date: t.date().opt(),
      /** Money set aside (envelopes). */
      saved: t.money(),
      account_id: t.ref("account").opt(),
      colour: t.text(),
      archived: t.bool(),
    },
  },
  /** Detected or added subscription. */
  subscription: {
    fields: {
      name: t.text(),
      amount: t.money(),
      currency: t.currency(),
      period: t.enumOf(REPEATS),
      next_date: t.date(),
      previous_amount: t.money().opt(),
      account_id: t.ref("account").opt(),
      category_id: t.ref("category").opt(),
      status: t.enumOf(SUB_STATUSES),
      /** Merchant words used to find its charges. */
      match: t.text(),
      last_charged: t.date().opt(),
    },
  },
  /**
   * Lineup: anything paid for again — auto-charged subscriptions, prepaid plans renewed by choice,
   * things that run out (skincare), yearly bills. Its next cost is spread over the days until it ends
   * (accrual), so each month shows what to set aside and what the thing really costs.
   */
  lineup_item: {
    fields: {
      name: t.text(),
      kind: t.enumOf(LINEUP_KINDS),
      /** When the current period ends (next charge, plan expiry, estimated run-out). Editable: stretch it. */
      ends_on: t.date(),
      /** When the current period started; the accrual window runs from here to `ends_on`. */
      started_on: t.date(),
      /** Expected cost of the next renewal. */
      usual_amount: t.money(),
      /** Length of the usual renewal in days (30, 84, 90, 365…). */
      usual_days: t.int(),
      currency: t.currency(),
      /** Other renewal choices as JSON: [{"label":"1 year","days":365,"amount":359900}]. */
      options: t.text().opt(),
      /** Words in a payment that mean this item was renewed ("jio", "ovh"). */
      match: t.text().opt(),
      account_id: t.ref("account").opt(),
      category_id: t.ref("category").opt(),
      /** Remind this many days before it ends. */
      remind_days: t.int(),
      /** Money already put aside for the next renewal. */
      set_aside: t.money(),
      active: t.bool(),
      note: t.text().opt(),
    },
  },
  /** Loans and EMIs, entered by hand. */
  owed: {
    fields: {
      name: t.text(),
      kind: t.enumOf(OWED_KINDS),
      /** What is still owed now. */
      left: t.money(),
      /** Forced monthly part (the EMI). 0 when nothing is forced. */
      must_amount: t.money(),
      /** Day of month it is due. */
      due_day: t.int().opt(),
      /** emi: instalments still to pay. */
      months_left: t.int().opt(),
      /** What you usually pay in total each month (suggested when planning). */
      usual_amount: t.money().opt(),
      currency: t.currency(),
      /** Paid from (bank) or sits on (card). */
      account_id: t.ref("account").opt(),
      remind_days: t.int(),
      active: t.bool(),
      note: t.text().opt(),
      /** Paid ahead: nothing is forced until after this date (12 EMIs paid at once). */
      paid_until: t.date().opt(),
    },
  },
  /** Money put into something you own (fund, FD, gold), entered by hand. */
  investment: {
    fields: {
      name: t.text(),
      mode: t.enumOf(INVEST_MODES),
      /** fixed: the monthly amount; choice: what you usually put in. */
      amount: t.money(),
      /** fixed: day of month. */
      day: t.int().opt(),
      currency: t.currency(),
      account_id: t.ref("account").opt(),
      /** Total put in so far. */
      put_in: t.money(),
      /** What it is worth, when you last checked (optional). */
      worth: t.money().opt(),
      worth_on: t.date().opt(),
      remind_days: t.int(),
      active: t.bool(),
      note: t.text().opt(),
      /** Fixed investments paid ahead: nothing is forced until after this date. */
      paid_until: t.date().opt(),
    },
  },
  /** "This month I'll put ₹52,000 extra into the education loan." Held back from Free until paid or closed. */
  month_plan: {
    fields: {
      /** "YYYY-MM". */
      month: t.text(),
      target_kind: t.enumOf(FOR_KINDS),
      target_id: t.text(),
      amount: t.money(),
      closed: t.bool(),
    },
  },
  /** Learned clean-up: raw merchant text containing `pattern` → `name` (and category). */
  merchant_rule: {
    fields: {
      pattern: t.text(),
      name: t.text(),
      category_id: t.ref("category").opt(),
    },
  },
  /** A saved Statement filter ("Studio, this FY"). Filters stored as a JSON string. */
  saved_view: {
    fields: {
      name: t.text(),
      filters: t.text(),
    },
  },
  /**
   * A payment spotted in an SMS, notification or email, waiting in To confirm. Written by the server;
   * clients accept (creating an entry) or dismiss it.
   */
  detection: {
    fields: {
      source: t.enumOf(DETECTION_SOURCES),
      /** Server-side raw message id. */
      source_ref: t.text(),
      /** Which inbox or app it came from ("me@gmail.com", "HDFCBK"). */
      source_account: t.text(),
      sender: t.text(),
      snippet: t.text(),
      rule_id: t.text(),
      direction: t.enumOf(DIRECTIONS),
      amount: t.money(),
      currency: t.currency(),
      account_id: t.ref("account").opt(),
      last4: t.text().opt(),
      merchant: t.text().opt(),
      date: t.date(),
      status: t.enumOf(DETECTION_STATUSES),
      /** Entry created when accepted. */
      entry_id: t.ref("entry").opt(),
      /** An existing entry that looks like the same payment. */
      match_entry_id: t.ref("entry").opt(),
      /** What accepting should create: transfer, card_payment, refund, settlement… (default by direction). */
      suggested_kind: t.enumOf(ENTRY_KINDS).opt(),
      to_account_id: t.ref("account").opt(),
      category_id: t.ref("category").opt(),
      /** Other detection this pairs with (both sides of an own-account transfer). */
      pair_id: t.ref("detection").opt(),
    },
  },
  /** One row per user, id "main". */
  settings: {
    fields: {
      base_currency: t.currency(),
      grouping: t.enumOf(GROUPINGS),
      /** 1–12. April (4) by default for INR. */
      fy_start_month: t.int(),
      /** Null means "last used". */
      default_account_id: t.ref("account").opt(),
      onboarded: t.bool(),
      /** Trip mode: new entries go into this event. */
      active_event_id: t.ref("event").opt(),
      assistant_on: t.bool().opt(),
      assistant_model: t.text().opt(),
      assistant_scope: t.enumOf(ASSISTANT_SCOPES).opt(),
      assistant_bubble: t.bool().opt(),
      /** Your own UPI id, put in reminders so friends who owe you can pay in one tap. */
      upi_id: t.text().opt(),
      /** What the app is used for; null = full. Chosen in setup, changeable in Settings. */
      mode: t.enumOf(APP_MODES).opt(),
    },
  },
} satisfies Record<string, EntityDef>;

export type EntityName = keyof typeof entities;
export const ENTITY_NAMES = Object.keys(entities) as EntityName[];

export type Account = RecordOf<typeof entities.account>;
export type Category = RecordOf<typeof entities.category>;
export type Entry = RecordOf<typeof entities.entry>;
export type Share = RecordOf<typeof entities.share>;
export type Person = RecordOf<typeof entities.person>;
export type Group = RecordOf<typeof entities.group>;
export type Iou = RecordOf<typeof entities.iou>;
export type Event = RecordOf<typeof entities.event>;
export type Planned = RecordOf<typeof entities.planned>;
export type Source = RecordOf<typeof entities.source>;
export type Goal = RecordOf<typeof entities.goal>;
export type Subscription = RecordOf<typeof entities.subscription>;
export type MerchantRule = RecordOf<typeof entities.merchant_rule>;
export type LineupItem = RecordOf<typeof entities.lineup_item>;
export type Owed = RecordOf<typeof entities.owed>;
export type Investment = RecordOf<typeof entities.investment>;
export type MonthPlan = RecordOf<typeof entities.month_plan>;
export type SavedView = RecordOf<typeof entities.saved_view>;
export type Detection = RecordOf<typeof entities.detection>;
export type Settings = RecordOf<typeof entities.settings>;

export interface EntityMap {
  account: Account;
  category: Category;
  entry: Entry;
  share: Share;
  person: Person;
  group: Group;
  iou: Iou;
  event: Event;
  planned: Planned;
  source: Source;
  goal: Goal;
  subscription: Subscription;
  lineup_item: LineupItem;
  owed: Owed;
  investment: Investment;
  month_plan: MonthPlan;
  merchant_rule: MerchantRule;
  saved_view: SavedView;
  detection: Detection;
  settings: Settings;
}
