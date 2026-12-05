# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_05_100001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "alerts", force: :cascade do |t|
    t.string "title", null: false
    t.string "severity", null: false
    t.string "metric", null: false
    t.decimal "threshold", precision: 12, scale: 2
    t.decimal "observed", precision: 12, scale: 2
    t.bigint "bank_id"
    t.bigint "merchant_id"
    t.string "payment_method"
    t.string "status", default: "open", null: false
    t.datetime "triggered_at", null: false
    t.datetime "resolved_at"
    t.boolean "simulated", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bank_id"], name: "index_alerts_on_bank_id"
    t.index ["merchant_id"], name: "index_alerts_on_merchant_id"
    t.index ["triggered_at"], name: "index_alerts_on_triggered_at"
  end

  create_table "banks", force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.string "short_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_banks_on_code", unique: true
  end

  create_table "events", force: :cascade do |t|
    t.string "kind", null: false
    t.string "source", null: false
    t.string "title", null: false
    t.text "body"
    t.bigint "bank_id"
    t.bigint "merchant_id"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bank_id"], name: "index_events_on_bank_id"
    t.index ["merchant_id"], name: "index_events_on_merchant_id"
    t.index ["occurred_at"], name: "index_events_on_occurred_at"
  end

  create_table "failure_reasons", force: :cascade do |t|
    t.string "code", null: false
    t.string "label", null: false
    t.string "category", null: false
    t.boolean "retryable", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_failure_reasons_on_code", unique: true
  end

  create_table "interactions", force: :cascade do |t|
    t.bigint "visitor_id", null: false
    t.string "kind", null: false
    t.string "task_type"
    t.string "widget_id"
    t.string "goal_text"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["visitor_id", "created_at"], name: "index_interactions_on_visitor_id_and_created_at"
    t.index ["visitor_id"], name: "index_interactions_on_visitor_id"
  end

  create_table "merchants", force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.string "category", null: false
    t.string "city", null: false
    t.string "risk_tier", default: "standard", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_merchants_on_code", unique: true
  end

  create_table "refunds", force: :cascade do |t|
    t.bigint "payment_id", null: false
    t.bigint "merchant_id", null: false
    t.bigint "amount_paise", null: false
    t.string "status", null: false
    t.string "kind", null: false
    t.string "reason", null: false
    t.datetime "requested_at", null: false
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["merchant_id"], name: "index_refunds_on_merchant_id"
    t.index ["payment_id"], name: "index_refunds_on_payment_id"
    t.index ["status", "requested_at"], name: "index_refunds_on_status_and_requested_at"
  end

  create_table "settlements", force: :cascade do |t|
    t.bigint "merchant_id", null: false
    t.date "business_date", null: false
    t.bigint "gross_paise", default: 0, null: false
    t.bigint "fees_paise", default: 0, null: false
    t.bigint "refunds_paise", default: 0, null: false
    t.bigint "net_paise", default: 0, null: false
    t.string "status", default: "scheduled", null: false
    t.string "hold_reason"
    t.string "utr"
    t.datetime "settled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_date", "status"], name: "index_settlements_on_business_date_and_status"
    t.index ["merchant_id", "business_date"], name: "index_settlements_on_merchant_id_and_business_date", unique: true
    t.index ["merchant_id"], name: "index_settlements_on_merchant_id"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "timer_runs", force: :cascade do |t|
    t.bigint "visitor_id", null: false
    t.string "mode", null: false
    t.integer "clicks", null: false
    t.integer "duration_ms", null: false
    t.string "answer_bank", null: false
    t.string "answer_method", null: false
    t.boolean "correct", null: false
    t.string "viewport"
    t.datetime "created_at", null: false
    t.index ["visitor_id", "created_at"], name: "index_timer_runs_on_visitor_id_and_created_at"
    t.index ["visitor_id"], name: "index_timer_runs_on_visitor_id"
  end

  create_table "transactions", force: :cascade do |t|
    t.string "reference", null: false
    t.bigint "merchant_id", null: false
    t.bigint "bank_id", null: false
    t.string "payment_method", null: false
    t.string "status", null: false
    t.bigint "failure_reason_id"
    t.bigint "amount_paise", null: false
    t.integer "latency_ms", null: false
    t.string "customer_ref", null: false
    t.bigint "retry_of_id"
    t.bigint "settlement_id"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bank_id", "payment_method", "occurred_at"], name: "idx_on_bank_id_payment_method_occurred_at_a4c5cd7b8b"
    t.index ["bank_id"], name: "index_transactions_on_bank_id"
    t.index ["failure_reason_id"], name: "index_transactions_on_failure_reason_id"
    t.index ["merchant_id"], name: "index_transactions_on_merchant_id"
    t.index ["occurred_at"], name: "index_transactions_on_occurred_at"
    t.index ["reference"], name: "index_transactions_on_reference", unique: true
    t.index ["retry_of_id"], name: "index_transactions_on_retry_of_id"
    t.index ["settlement_id"], name: "index_transactions_on_settlement_id"
    t.index ["status", "occurred_at"], name: "index_transactions_on_status_and_occurred_at"
  end

  create_table "visitors", force: :cascade do |t|
    t.string "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "profile", default: "default", null: false
    t.index ["token"], name: "index_visitors_on_token", unique: true
  end

  create_table "widget_feedbacks", force: :cascade do |t|
    t.bigint "visitor_id", null: false
    t.string "task_type", null: false
    t.string "widget_id", null: false
    t.boolean "pinned", default: false, null: false
    t.boolean "dismissed", default: false, null: false
    t.decimal "weight", precision: 4, scale: 2, default: "1.0", null: false
    t.decimal "dwell_bonus", precision: 4, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["visitor_id", "task_type", "widget_id"], name: "index_widget_feedbacks_unique", unique: true
    t.index ["visitor_id"], name: "index_widget_feedbacks_on_visitor_id"
  end

  add_foreign_key "alerts", "banks"
  add_foreign_key "alerts", "merchants"
  add_foreign_key "events", "banks"
  add_foreign_key "events", "merchants"
  add_foreign_key "interactions", "visitors"
  add_foreign_key "refunds", "merchants"
  add_foreign_key "refunds", "transactions", column: "payment_id"
  add_foreign_key "settlements", "merchants"
  add_foreign_key "timer_runs", "visitors"
  add_foreign_key "transactions", "banks"
  add_foreign_key "transactions", "failure_reasons"
  add_foreign_key "transactions", "merchants"
  add_foreign_key "transactions", "settlements"
  add_foreign_key "transactions", "transactions", column: "retry_of_id"
  add_foreign_key "widget_feedbacks", "visitors"
end
