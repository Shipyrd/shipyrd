class BackfillUsersToken < ActiveRecord::Migration[8.1]
  def up
    User.where(token: nil).find_each do |user|
      user.update_column(:token, User.generate_unique_secure_token(length: 64))
    end
  end

  def down; end
end
