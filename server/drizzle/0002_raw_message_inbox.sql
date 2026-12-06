DROP INDEX "raw_messages_external";--> statement-breakpoint
CREATE UNIQUE INDEX "raw_messages_external" ON "raw_messages" USING btree ("user_id","source","source_account","external_id");