DROP TABLE "book" CASCADE;--> statement-breakpoint
DROP TABLE "emi_plan" CASCADE;--> statement-breakpoint
DROP TABLE "loan" CASCADE;--> statement-breakpoint
ALTER TABLE "detection" DROP COLUMN "book_id";--> statement-breakpoint
ALTER TABLE "entry" DROP COLUMN "book_id";--> statement-breakpoint
ALTER TABLE "entry" DROP COLUMN "emi_plan_id";--> statement-breakpoint
ALTER TABLE "entry" DROP COLUMN "loan_id";--> statement-breakpoint
ALTER TABLE "entry" DROP COLUMN "prepayment";--> statement-breakpoint
ALTER TABLE "lineup_item" DROP COLUMN "book_id";--> statement-breakpoint
ALTER TABLE "merchant_rule" DROP COLUMN "book_id";--> statement-breakpoint
ALTER TABLE "planned" DROP COLUMN "book_id";--> statement-breakpoint
ALTER TABLE "settings" DROP COLUMN "default_book_id";--> statement-breakpoint
ALTER TABLE "settings" DROP COLUMN "save_buffer";--> statement-breakpoint
ALTER TABLE "source" DROP COLUMN "book_id";