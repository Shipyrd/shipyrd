class RemoveRedundantApplicationIndexFromDeploys < ActiveRecord::Migration[8.1]
  def change
    remove_index :deploys, :application_id, name: "index_deploys_on_application_id"
  end
end
