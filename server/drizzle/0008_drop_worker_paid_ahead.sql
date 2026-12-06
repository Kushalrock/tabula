DROP TABLE "holding" CASCADE;--> statement-breakpoint
DROP TABLE "imports" CASCADE;--> statement-breakpoint
ALTER TABLE "investment" ADD COLUMN "paid_until" text;--> statement-breakpoint
ALTER TABLE "owed" ADD COLUMN "paid_until" text;