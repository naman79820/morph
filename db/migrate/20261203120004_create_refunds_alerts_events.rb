# Refunds, monitoring alerts and the operational events feed.
class CreateRefundsAlertsEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :refunds do |t|
      t.references :payment, null: false, foreign_key: { to_table: :transactions }
      t.references :merchant, null: false, foreign_key: true
      t.bigint :amount_paise, null: false
      t.string :status, null: false # pending, processing, completed, failed
      t.string :kind, null: false # customer, auto_reversal
      t.string :reason, null: false
      t.datetime :requested_at, null: false
      t.datetime :processed_at
      t.timestamps
    end
    add_index :refunds, %i[status requested_at]

    create_table :alerts do |t|
      t.string :title, null: false
      t.string :severity, null: false # info, warning, critical
      t.string :metric, null: false
      t.decimal :threshold, precision: 12, scale: 2
      t.decimal :observed, precision: 12, scale: 2
      t.references :bank, foreign_key: true
      t.references :merchant, foreign_key: true
      t.string :payment_method
      t.string :status, null: false, default: "open" # open, acknowledged, resolved
      t.datetime :triggered_at, null: false
      t.datetime :resolved_at
      # True only for alerts raised by the on-screen simulation control (Task 6).
      t.boolean :simulated, null: false, default: false
      t.timestamps
    end
    add_index :alerts, :triggered_at

    create_table :events do |t|
      t.string :kind, null: false # deploy, bank_status, config, alert, note
      t.string :source, null: false
      t.string :title, null: false
      t.text :body
      t.references :bank, foreign_key: true
      t.references :merchant, foreign_key: true
      t.datetime :occurred_at, null: false
      t.timestamps
    end
    add_index :events, :occurred_at
  end
end
