CREATE SEQUENCE "public"."change_seq" INCREMENT BY 1 MINVALUE 1 MAXVALUE 9223372036854775807 START WITH 1 CACHE 1;--> statement-breakpoint
CREATE TABLE "account" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"nickname" text,
	"kind" text NOT NULL,
	"currency" text NOT NULL,
	"opening_balance" bigint NOT NULL,
	"colour" text,
	"last4" text,
	"archived" boolean NOT NULL,
	"sort" integer NOT NULL,
	CONSTRAINT "account_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "book" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"kind" text NOT NULL,
	"colour" text NOT NULL,
	"archived" boolean NOT NULL,
	"sort" integer NOT NULL,
	CONSTRAINT "book_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "category" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"direction" text NOT NULL,
	"keywords" text[] NOT NULL,
	"archived" boolean NOT NULL,
	"sort" integer NOT NULL,
	CONSTRAINT "category_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "entry" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"kind" text NOT NULL,
	"amount" bigint NOT NULL,
	"currency" text NOT NULL,
	"base_amount" bigint NOT NULL,
	"rate" text NOT NULL,
	"account_id" text NOT NULL,
	"to_account_id" text,
	"book_id" text NOT NULL,
	"category_id" text,
	"note" text NOT NULL,
	"merchant" text,
	"date" text NOT NULL,
	"tags" text[] NOT NULL,
	"source" text NOT NULL,
	CONSTRAINT "entry_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "sessions" (
	"id" text PRIMARY KEY NOT NULL,
	"user_id" text NOT NULL,
	"token_hash" text NOT NULL,
	"device_name" text NOT NULL,
	"platform" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"last_used_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "sessions_token_hash_unique" UNIQUE("token_hash")
);
--> statement-breakpoint
CREATE TABLE "settings" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"base_currency" text NOT NULL,
	"grouping" text NOT NULL,
	"fy_start_month" integer NOT NULL,
	"default_book_id" text,
	"default_account_id" text,
	"onboarded" boolean NOT NULL,
	CONSTRAINT "settings_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
CREATE TABLE "users" (
	"id" text PRIMARY KEY NOT NULL,
	"email" text NOT NULL,
	"password_hash" text NOT NULL,
	"must_change_password" boolean DEFAULT true NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"last_seen_at" timestamp with time zone,
	CONSTRAINT "users_email_unique" UNIQUE("email")
);
--> statement-breakpoint
ALTER TABLE "account" ADD CONSTRAINT "account_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "book" ADD CONSTRAINT "book_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "category" ADD CONSTRAINT "category_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entry" ADD CONSTRAINT "entry_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sessions" ADD CONSTRAINT "sessions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "settings" ADD CONSTRAINT "settings_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "account_user_seq" ON "account" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "book_user_seq" ON "book" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "category_user_seq" ON "category" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "entry_user_seq" ON "entry" USING btree ("user_id","seq");--> statement-breakpoint
CREATE INDEX "settings_user_seq" ON "settings" USING btree ("user_id","seq");