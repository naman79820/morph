# Payment attempts. Amounts are integer paise to avoid float rounding.
class CreateTransactions < ActiveRecord::Migration[8.1]
  def change
    create_table :transactions do |t|
      t.string :reference, null: false
      t.references :merchant, null: false, foreign_key: true
      t.references :bank, null: false, foreign_key: true
      t.string :payment_method, null: false # upi, card, netbanking
      t.string :status, null: false # success, failed, pending
      t.references :failure_reason, foreign_key: true
      t.bigint :amount_paise, null: false
      t.integer :latency_ms, null: false
      t.string :customer_ref, null: false
      # A customer retry of an earlier failed attempt points back at it.
      t.references :retry_of, foreign_key: { to_table: :transactions }
      t.references :settlement, foreign_key: true
      t.datetime :occurred_at, null: false
      t.timestamps
    end
    add_index :transactions, :reference, unique: true
    add_index :transactions, :occurred_at
    add_index :transactions, %i[status occurred_at]
    add_index :transactions, %i[bank_id payment_method occurred_at]
  end
end
