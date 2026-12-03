# Reference data: issuer banks, merchants and the catalogue of failure reasons.
class CreateReferenceTables < ActiveRecord::Migration[8.1]
  def change
    create_table :banks do |t|
      t.string :name, null: false
      t.string :code, null: false
      t.string :short_name, null: false
      t.timestamps
    end
    add_index :banks, :code, unique: true

    create_table :merchants do |t|
      t.string :name, null: false
      t.string :code, null: false
      t.string :category, null: false
      t.string :city, null: false
      t.string :risk_tier, null: false, default: "standard"
      t.timestamps
    end
    add_index :merchants, :code, unique: true

    create_table :failure_reasons do |t|
      t.string :code, null: false
      t.string :label, null: false
      t.string :category, null: false # bank, network, customer or merchant
      t.boolean :retryable, null: false, default: false
      t.timestamps
    end
    add_index :failure_reasons, :code, unique: true
  end
end
