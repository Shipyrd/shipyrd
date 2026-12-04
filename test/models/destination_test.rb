require "test_helper"

class DestinationTest < ActiveSupport::TestCase
  setup do
    @application = create(:application)
  end

  describe "display_name" do
    it "returns name if present" do
      destination = build(:destination)

      assert_equal "default", destination.display_name

      destination.name = ""
      assert_equal "default", destination.display_name

      destination.name = "production"
      assert_equal "production", destination.display_name
    end
  end

  describe "name" do
    it "is unique within its application" do
      create(:destination, application: @application, name: "production")

      duplicate = build(:destination, application: @application, name: "production")

      assert_not duplicate.valid?
      assert_equal ["has already been taken"], duplicate.errors[:name]
      assert build(:destination, name: "production").valid?
    end

    it "is refused by the database too, without the validation" do
      create(:destination, application: @application, name: "production")

      assert_raises(ActiveRecord::RecordNotUnique) do
        build(:destination, application: @application, name: "production").save!(validate: false)
      end
    end

    it "allows one default, the destination whose name is nil" do
      create(:destination, application: @application, name: nil)

      assert_not build(:destination, application: @application, name: nil).valid?
    end
  end

  it "lock/unlock" do
    destination = create(:destination, application: @application)
    user = create(:user)

    freeze_time do
      destination.expects(:dispatch_notifications).with(:lock, {locked_at: Time.current, user_id: user.id})

      destination.lock!(user)
    end

    assert destination.locked?
    assert_equal user, destination.locker
    assert destination.locked_at

    destination.expects(:dispatch_notifications).with(:unlock, {user_id: user.id})

    destination.unlock!(user)

    assert_not destination.locked?
    assert_not destination.locker
    assert_not destination.locked_at
  end

  describe "locked_by" do
    it "returns display_name of locker when locked" do
      destination = create(:destination, application: @application)
      user = create(:user, name: "John Doe", username: "https://github.com/johndoe")

      destination.lock!(user)

      assert_equal user.display_name, destination.locked_by
    end

    it "returns nil when not locked" do
      destination = create(:destination, application: @application)

      assert_nil destination.locked_by
    end

    it "returns nil when locker is nil" do
      destination = create(:destination, application: @application)
      destination.update!(locked_at: Time.current, locker: nil)

      assert_nil destination.locked_by
    end
  end

  it "dispatch_notifications" do
    destination = create(:destination, application: @application)
    user = create(:user)
    webhook = @application.webhooks.create!(user: user, url: "https://example.com")
    channel = webhook.channel
    event = :lock

    assert_difference -> { channel.notifications.count }, 1 do
      destination.dispatch_notifications(event, {test: "test"})
    end

    notification = channel.notifications.last

    assert_equal event, notification.event
    assert_equal({"test" => "test"}, notification.details)
  end

  describe "on_deck_url" do
    it "is nil if hasn't been successfully deployed" do
      create(:deploy,
        service_version: "shipyrd@123",
        application: @application,
        version: "123",
        status: "pre-build",
        command: :deploy)

      Application.last.update(
        repository_url: "https://github.com/shipyrd/shipyrd"
      )

      assert_not Destination.last.on_deck_url
    end

    it "is nil if last deploy was uncommitted" do
      create(:deploy,
        service_version: "shipyrd@123",
        application: @application,
        version: "123_uncommitted",
        status: "post-deploy",
        command: :deploy)

      @application.update(
        repository_url: "https://github.com/shipyrd/shipyrd"
      )

      assert_not Destination.last.on_deck_url
    end

    it "returns a compare URL" do
      create(:deploy,
        application: @application,
        service_version: "shipyrd@123",
        version: "123",
        status: "post-deploy",
        command: :deploy)

      @application.update(
        repository_url: "https://github.com/shipyrd/shipyrd"
      )

      destination = Destination.last

      assert_equal "https://github.com/shipyrd/shipyrd/compare/123...main", destination.on_deck_url

      destination.update(branch: nil)
      assert_not destination.on_deck_url
    end
  end

  describe "outside_business_hours?" do
    it "returns false when auto_lock_outside_business_hours is disabled" do
      destination = create(:destination, application: @application, auto_lock_outside_business_hours: false)

      assert_not destination.outside_business_hours?
    end

    it "returns false when within business hours" do
      @application.organization.update!(
        time_zone: "Central Time (US & Canada)",
        business_hours_start: 9,
        business_hours_end: 17
      )
      destination = create(:destination, application: @application, auto_lock_outside_business_hours: true)

      travel_to Time.find_zone("Central Time (US & Canada)").local(2026, 3, 12, 12, 0, 0) do
        assert_not destination.outside_business_hours?
      end
    end

    it "returns true when outside business hours" do
      @application.organization.update!(
        time_zone: "Central Time (US & Canada)",
        business_hours_start: 9,
        business_hours_end: 17
      )
      destination = create(:destination, application: @application, auto_lock_outside_business_hours: true)

      travel_to Time.find_zone("Central Time (US & Canada)").local(2026, 3, 12, 20, 0, 0) do
        assert destination.outside_business_hours?
      end
    end

    it "returns false when no time zone is configured" do
      destination = create(:destination, application: @application, auto_lock_outside_business_hours: true)

      assert_not destination.outside_business_hours?
    end
  end

  it "new_servers_available?" do
    destination = create(:destination, application: @application)

    assert_not destination.new_servers_available?

    server = destination.servers.create!(host: "123.456.789.0")

    assert destination.reload.new_servers_available?

    server.update!(last_connected_at: Time.current)

    assert_not destination.new_servers_available?
  end

  describe "lock!" do
    setup do
      @destination = create(:destination, application: @application)
      @ada = create(:user)
      @grace = create(:user)
    end

    it "locks a free destination and notifies once" do
      @destination.expects(:dispatch_notifications).with(:lock, anything).once

      @destination.lock!(@ada)

      assert_equal @ada, @destination.reload.locker
    end

    it "raises AlreadyLocked for a locked destination, whoever holds it, and changes nothing" do
      @destination.lock!(@grace)
      locked_at = @destination.reload.locked_at
      @destination.expects(:dispatch_notifications).never

      [@ada, @grace].each do |user|
        assert_raises(Destination::AlreadyLocked) { @destination.lock!(user) }
      end

      assert_equal locked_at, @destination.reload.locked_at
    end

    it "says who holds it" do
      @destination.lock!(@grace)

      error = assert_raises(Destination::AlreadyLocked) { @destination.lock!(@ada) }
      assert_equal "#{@destination.display_name} is already locked by #{@grace.display_name}.", error.message
    end

    # A caller holding a stale copy: someone locked it since this one was
    # loaded. The row lock reloads, so the check is made on the truth.
    it "checks the row as it is now, not as it was loaded" do
      stale = Destination.find(@destination.id)
      @destination.lock!(@grace)

      assert_raises(Destination::AlreadyLocked) { stale.lock!(@ada) }
      assert_equal @grace, stale.locker
      assert_equal @grace, @destination.reload.locker
    end
  end

  describe "unlock!" do
    setup do
      @destination = create(:destination, application: @application)
      @ada = create(:user)
      @grace = create(:user)
    end

    it "unlocks anyone's lock and notifies once" do
      @destination.lock!(@grace)
      @destination.expects(:dispatch_notifications).with(:unlock, anything).once

      @destination.unlock!(@ada)

      assert_not @destination.reload.locked?
    end

    it "is a no-op for a destination that is not locked, and notifies nothing" do
      @destination.expects(:dispatch_notifications).never

      @destination.unlock!(@ada)

      assert_not @destination.reload.locked?
    end

    # Two unlocks at once: the second, even from a copy loaded while it was
    # still locked, finds it unlocked under the row lock.
    it "a second unlock from a stale copy is a no-op and notifies nothing" do
      @destination.lock!(@grace)
      stale = Destination.find(@destination.id)
      @destination.unlock!(@ada)

      stale.expects(:dispatch_notifications).never
      stale.unlock!(@ada)
    end
  end
end
