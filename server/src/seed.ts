// Starter categories for a new user. Accounts, base currency and settings come from onboarding,
// because no currency is assumed.

import { newId } from "@tabula/shared";
import type { EntityName } from "@tabula/schema";
import { serverWrite } from "./sync.ts";

const EXPENSE: [string, string[]][] = [
  ["Food", ["swiggy", "zomato", "lunch", "dinner", "breakfast", "chai", "coffee", "restaurant"]],
  ["Groceries", ["grocery", "groceries", "blinkit", "zepto", "bigbasket", "vegetables"]],
  ["Travel", ["uber", "ola", "cab", "auto", "metro", "flight", "train", "petrol", "fuel"]],
  ["Shopping", ["amazon", "flipkart", "myntra", "shoes", "clothes"]],
  ["Bills", ["electricity", "internet", "wifi", "recharge", "phone", "gas"]],
  ["Rent and coworking", ["rent", "coworking"]],
  ["Health", ["doctor", "medicine", "pharmacy", "gym"]],
  ["Entertainment", ["movie", "netflix", "spotify", "concert"]],
  ["Gifts", ["gift"]],
  ["Other", []],
];
const INCOME: [string, string[]][] = [
  ["Salary", ["salary"]],
  ["Client work", ["invoice", "client"]],
  ["Rent received", []],
  ["Interest", ["interest"]],
  ["Refunds", ["refund", "cashback"]],
  ["Other income", []],
];

export async function seedUser(userId: string): Promise<void> {
  const changes: { entity: EntityName; record: Record<string, unknown> & { id: string } }[] = [];
  EXPENSE.forEach(([name, keywords], i) =>
    changes.push({ entity: "category", record: { id: newId(), name, direction: "expense", keywords, archived: false, sort: i } }),
  );
  INCOME.forEach(([name, keywords], i) =>
    changes.push({ entity: "category", record: { id: newId(), name, direction: "income", keywords, archived: false, sort: i } }),
  );
  await serverWrite(userId, changes);
}
