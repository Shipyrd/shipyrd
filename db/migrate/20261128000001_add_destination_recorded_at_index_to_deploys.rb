class AddDestinationRecordedAtIndexToDeploys < ActiveRecord::Migration[8.1]
  def change
    add_index :deploys, %i[application_id destination recorded_at],
      name: "index_deploys_on_application_destination_recorded_at"
  end
end
