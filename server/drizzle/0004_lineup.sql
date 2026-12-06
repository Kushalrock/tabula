CREATE TABLE "lineup_item" (
	"user_id" text NOT NULL,
	"id" text NOT NULL,
	"updated_at" text NOT NULL,
	"deleted" boolean DEFAULT false NOT NULL,
	"seq" bigint DEFAULT nextval('change_seq') NOT NULL,
	"name" text NOT NULL,
	"kind" text NOT NULL,
	"ends_on" text NOT NULL,
	"started_on" text NOT NULL,
	"usual_amount" bigint NOT NULL,
	"usual_days" integer NOT NULL,
	"currency" text NOT NULL,
	"options" text,
	"match" text,
	"account_id" text,
	"category_id" text,
	"book_id" text,
	"remind_days" integer NOT NULL,
	"set_aside" bigint NOT NULL,
	"active" boolean NOT NULL,
	"note" text,
	CONSTRAINT "lineup_item_user_id_id_pk" PRIMARY KEY("user_id","id")
);
--> statement-breakpoint
ALTER TABLE "lineup_item" ADD CONSTRAINT "lineup_item_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "lineup_item_user_seq" ON "lineup_item" USING btree ("user_id","seq");