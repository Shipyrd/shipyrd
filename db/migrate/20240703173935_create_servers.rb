# frozen_string_literal: true

class CreateServers < ActiveRecord::Migration[7.1]
  def change
    create_table :servers do |t|
      t.references :destination, null: false, foreign_key: true, type: :bigint
      t.string :ip

      t.timestamps
      t.index %i[destination_id ip], unique: true
    end
  end
end
