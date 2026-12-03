# One settlement per merchant per business date (T+1 payout).
class CreateSettlements < ActiveRecord::Migration[8.1]
  def change
    create_table :settlements do |t|
      t.references :merchant, null: false, foreign_key: true
      t.date :business_date, null: false
      t.bigint :gross_paise, null: false, default: 0
      t.bigint :fees_paise, null: false, default: 0
      t.bigint :refunds_paise, null: false, default: 0
      t.bigint :net_paise, null: false, default: 0
      t.string :status, null: false, default: "scheduled" # scheduled, settled, held
      t.string :hold_reason
      t.string :utr
      t.datetime :settled_at
      t.timestamps
    end
    add_index :settlements, %i[merchant_id business_date], unique: true
    add_index :settlements, %i[business_date status]
  end
end
