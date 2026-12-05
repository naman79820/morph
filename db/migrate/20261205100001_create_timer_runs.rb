# Task timer runs: how long, and how many clicks, one visitor took to find
# the planted root cause, on the static dashboard or in the morphed
# workspace. Kept apart from the feedback tables on purpose, so "Reset what
# Morph has learned" never removes a recorded run.
class CreateTimerRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :timer_runs do |t|
      t.references :visitor, null: false, foreign_key: true
      t.string :mode, null: false          # "dashboard" or "workspace"
      t.integer :clicks, null: false
      t.integer :duration_ms, null: false
      t.string :answer_bank, null: false   # what the visitor said the cause was
      t.string :answer_method, null: false
      t.boolean :correct, null: false      # decided on the server
      t.string :viewport
      t.datetime :created_at, null: false
    end
    add_index :timer_runs, %i[visitor_id created_at]
  end
end
