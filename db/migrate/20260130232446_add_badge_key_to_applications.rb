# frozen_string_literal: true

class AddBadgeKeyToApplications < ActiveRecord::Migration[8.1]
  def change
    add_column :applications, :badge_key, :string

    Application.find_each(&:regenerate_badge_key)
  end
end
