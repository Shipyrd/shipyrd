class BackfillUsersToken < ActiveRecord::Migration[8.1]
  class User < ActiveRecord::Base
    self.table_name = "users"
  end

  def up
    User.where(token: nil).find_each do |user|
      user.update_column(:token, SecureRandom.base58(64))
    end
  end

  def down; end
end
