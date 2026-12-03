require "test_helper"
require Rails.root.join("db/migrate/20261203000001_backfill_users_token")

class BackfillUsersTokenTest < ActiveSupport::TestCase
  test "gives users without a token one, and leaves existing tokens alone" do
    tokenless = create(:user)
    tokenless.update!(token: nil)
    existing = create(:user)

    assert_no_changes -> { existing.reload.token } do
      ActiveRecord::Migration.suppress_messages { BackfillUsersToken.new.up }
    end

    assert_equal 64, tokenless.reload.token.length
  end
end
