CREATE TABLE "emi_plan" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"account_id" text NOT NULL,
	"name" text NOT NULL,
	"principal" bigint NOT NULL,
	"instalment" bigint NOT NULL,
	"months" integer NOT NULL,
	"start" text NOT NULL,
	"rate" text NOT NULL,
	"closed" boolean NOT NULL,
	CONSTRAINT "emi_plan_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "event" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"kind" text NOT NULL,
	"start" text NOT NULL,
	"end" text,
	"budget" bigint,
	"currency" text NOT NULL,
	"member_ids" text[] NOT NULL,
	"trip_rate" text,
	"colour" text NOT NULL,
	"settled" boolean NOT NULL,
	"archived" boolean NOT NULL,
	CONSTRAINT "event_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "files" (
	"id" text PRIMARY KEY NOT NULL,
	"user_id" text NOT NULL,
	"name" text NOT NULL,
	"mime" text NOT NULL,
	"size" integer NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "fx_rates" (
	"date" text NOT NULL,
	"base" text NOT NULL,
	"quote" text NOT NULL,
	"rate" text NOT NULL,
	CONSTRAINT "fx_rates_date_base_quote_pk" PRIMARY KEY("date","base","quote")
);
--> statement-breakpoint
CREATE TABLE "goal" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"kind" text NOT NULL,
	"name" text NOT NULL,
	"target" bigint NOT NULL,
	"currency" text NOT NULL,
	"by_date" text,
	"saved" bigint NOT NULL,
	"account_id" text,
	"colour" text NOT NULL,
	"archived" boolean NOT NULL,
	CONSTRAINT "goal_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "group" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"member_ids" text[] NOT NULL,
	"archived" boolean NOT NULL,
	CONSTRAINT "group_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "holding" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"isin" text,
	"folio" text,
	"units" text NOT NULL,
	"nav" text NOT NULL,
	"value" bigint NOT NULL,
	"currency" text NOT NULL,
	"as_of" text NOT NULL,
	"goal_id" text,
	"archived" boolean NOT NULL,
	CONSTRAINT "holding_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "imports" (
	"id" text PRIMARY KEY NOT NULL,
	"user_id" text NOT NULL,
	"kind" text NOT NULL,
	"file_name" text NOT NULL,
	"account_id" text,
	"status" text NOT NULL,
	"result" text NOT NULL,
	"summary" text DEFAULT '' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "iou" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"person_id" text NOT NULL,
	"kind" text NOT NULL,
	"amount" bigint NOT NULL,
	"currency" text NOT NULL,
	"date" text NOT NULL,
	"note" text NOT NULL,
	"account_id" text,
	"event_id" text,
	CONSTRAINT "iou_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "loan" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"account_id" text NOT NULL,
	"name" text NOT NULL,
	"principal" bigint NOT NULL,
	"rate" text NOT NULL,
	"tenure_months" integer NOT NULL,
	"start" text NOT NULL,
	"emi" bigint NOT NULL,
	"prepay_choice" text NOT NULL,
	"prepay_amount" bigint,
	"prepay_every_months" integer,
	"closed" boolean NOT NULL,
	CONSTRAINT "loan_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "merchant_rule" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"pattern" text NOT NULL,
	"name" text NOT NULL,
	"category_id" text,
	"book_id" text,
	CONSTRAINT "merchant_rule_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "person" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"email" text,
	"upi_id" text,
	"archived" boolean NOT NULL,
	CONSTRAINT "person_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "planned" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"direction" text NOT NULL,
	"amount" bigint NOT NULL,
	"currency" text NOT NULL,
	"date" text NOT NULL,
	"repeat" text NOT NULL,
	"account_id" text,
	"book_id" text,
	"category_id" text,
	"source_id" text,
	"active" boolean NOT NULL,
	CONSTRAINT "planned_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "saved_view" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"filters" text NOT NULL,
	CONSTRAINT "saved_view_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "share" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"entry_id" text NOT NULL,
	"person_id" text,
	"owed" bigint NOT NULL,
	"paid" bigint NOT NULL,
	CONSTRAINT "share_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "source" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"direction" text NOT NULL,
	"book_id" text,
	"expected" bigint,
	"day" integer,
	"grace_days" integer NOT NULL,
	"recurring" boolean NOT NULL,
	"keywords" text[] NOT NULL,
	"archived" boolean NOT NULL,
	CONSTRAINT "source_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "subscription" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"amount" bigint NOT NULL,
	"currency" text NOT NULL,
	"period" text NOT NULL,
	"next_date" text NOT NULL,
	"previous_amount" bigint,
	"account_id" text,
	"category_id" text,
	"status" text NOT NULL,
	"match" text NOT NULL,
	"last_charged" text,
	CONSTRAINT "subscription_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "user_secrets" (
	"user_id" text NOT NULL,
	"name" text NOT NULL,
	"value" text NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "user_secrets_user_id_name_pk" PRIMARY KEY("user_id","name")
);
--> statement-breakpoint
ALTER TABLE "account" ADD COLUMN "credit_limit" bigint;--> statement-breakpoint
ALTER TABLE "account" ADD COLUMN "bill_day" integer;--> statement-breakpoint
ALTER TABLE "account" ADD COLUMN "due_day" integer;--> statement-breakpoint
ALTER TABLE "detection" ADD COLUMN "suggested_kind" text;--> statement-breakpoint
ALTER TABLE "detection" ADD COLUMN "to_account_id" text;--> statement-breakpoint
ALTER TABLE "detection" ADD COLUMN "category_id" text;--> statement-breakpoint
ALTER TABLE "detection" ADD COLUMN "book_id" text;--> statement-breakpoint
ALTER TABLE "detection" ADD COLUMN "pair_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "to_amount" bigint;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "event_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "just_me" boolean;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "fee" bigint;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "link_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "emi_plan_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "loan_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "prepayment" bigint;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "source_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "receipt_id" text;--> statement-breakpoint
ALTER TABLE "entry" ADD COLUMN "warranty_until" text;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "active_event_id" text;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "assistant_on" boolean;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "assistant_model" text;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "assistant_scope" text;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "assistant_bubble" boolean;--> statement-breakpoint
ALTER TABLE "settings" ADD COLUMN "save_buffer" bigint;--> statement-breakpoint
ALTER TABLE "emi_plan" ADD CONSTRAINT "emi_plan_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "event" ADD CONSTRAINT "event_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "files" ADD CONSTRAINT "files_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "goal" ADD CONSTRAINT "goal_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "group" ADD CONSTRAINT "group_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "holding" ADD CONSTRAINT "holding_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "imports" ADD CONSTRAINT "imports_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "iou" ADD CONSTRAINT "iou_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "loan" ADD CONSTRAINT "loan_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "merchant_rule" ADD CONSTRAINT "merchant_rule_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "person" ADD CONSTRAINT "person_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "planned" ADD CONSTRAINT "planned_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "saved_view" ADD CONSTRAINT "saved_view_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "share" ADD CONSTRAINT "share_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "source" ADD CONSTRAINT "source_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscription" ADD CONSTRAINT "subscription_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_secrets" ADD CONSTRAINT "user_secrets_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "emi_plan_user_seq" ON "emi_plan" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "event_user_seq" ON "event" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "goal_user_seq" ON "goal" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "group_user_seq" ON "group" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "holding_user_seq" ON "holding" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "iou_user_seq" ON "iou" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "loan_user_seq" ON "loan" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "merchant_rule_user_seq" ON "merchant_rule" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "person_user_seq" ON "person" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "planned_user_seq" ON "planned" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "saved_view_user_seq" ON "saved_view" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "share_user_seq" ON "share" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "source_user_seq" ON "source" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "subscription_user_seq" ON "subscription" USING btree ("user_id","seq");