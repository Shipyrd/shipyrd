class AddUniqueIndexToDestinationsName < ActiveRecord::Migration[8.1]
  def change
    remove_index :destinations, [:application_id, :name]
    add_index :destinations, [:application_id, :name], unique: true
  end
end
