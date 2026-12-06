CREATE TABLE "investment" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"mode" text NOT NULL,
	"amount" bigint NOT NULL,
	"day" integer,
	"currency" text NOT NULL,
	"account_id" text,
	"put_in" bigint NOT NULL,
	"worth" bigint,
	"worth_on" text,
	"remind_days" integer NOT NULL,
	"active" boolean NOT NULL,
	"note" text,
	CONSTRAINT "investment_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "month_plan" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"month" text NOT NULL,
	"target_kind" text NOT NULL,
	"target_id" text NOT NULL,
	"amount" bigint NOT NULL,
	"closed" boolean NOT NULL,
	CONSTRAINT "month_plan_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "owed" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"kind" text NOT NULL,
	"left" bigint NOT NULL,
	"must_amount" bigint NOT NULL,
	"due_day" integer,
	"months_left" integer,
	"usual_amount" bigint,
	"currency" text NOT NULL,
	"account_id" text,
	"remind_days" integer NOT NULL,
	"active" boolean NOT NULL,
	"note" text,
	CONSTRAINT "owed_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
ALTER TABLE "account" ADD COLUMN "min_balance" bigint;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "for_kind" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "for_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "interest" bigint;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "one_off" boolean;--> statement-breakpoint
ALTER TABLE "planned" ADD COLUMN "sure" boolean;--> statement-breakpoint
ALTER TABLE "investment" ADD CONSTRAINT "investment_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "month_plan" ADD CONSTRAINT "month_plan_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "owed" ADD CONSTRAINT "owed_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "investment_user_seq" ON "investment" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "month_plan_user_seq" ON "month_plan" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "owed_user_seq" ON "owed" USING btree ("user_id","seq");