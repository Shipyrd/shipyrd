# frozen_string_literal: true

class AddSlackUserIdToMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :slack_user_id, :string

    add_index :memberships, %i[organization_id slack_user_id], unique: true
  end
end
