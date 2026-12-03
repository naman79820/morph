# Anonymous visitors and what Morph has learned from each one.
# No login and no personal data: a visitor is only a random token held in
# a signed cookie.
class CreateVisitorsAndFeedback < ActiveRecord::Migration[8.1]
  def change
    create_table :visitors do |t|
      t.string :token, null: false
      t.timestamps
    end
    add_index :visitors, :token, unique: true

    # One row per visitor, task type and widget: is it pinned or dismissed,
    # and its learned weight (0.5 to 1.5; 1.0 means no opinion yet).
    create_table :widget_feedbacks do |t|
      t.references :visitor, null: false, foreign_key: true
      t.string :task_type, null: false
      t.string :widget_id, null: false
      t.boolean :pinned, null: false, default: false
      t.boolean :dismissed, null: false, default: false
      t.decimal :weight, precision: 4, scale: 2, null: false, default: 1.0
      # How much of the weight came from dwell time alone (capped).
      t.decimal :dwell_bonus, precision: 4, scale: 2, null: false, default: 0.0
      t.timestamps
    end
    add_index :widget_feedbacks, %i[visitor_id task_type widget_id], unique: true, name: "index_widget_feedbacks_unique"

    # A plain log of what the visitor did: pins, dismissals, restores,
    # dwell reports and token edits.
    create_table :interactions do |t|
      t.references :visitor, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :task_type
      t.string :widget_id
      t.string :goal_text
      t.jsonb :details, null: false, default: {}
      t.datetime :created_at, null: false
    end
    add_index :interactions, %i[visitor_id created_at]
  end
end
