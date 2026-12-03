# The accessibility profile a visitor chose in the header.
class AddProfileToVisitors < ActiveRecord::Migration[8.1]
  def change
    add_column :visitors, :profile, :string, null: false, default: "default"
  end
end
