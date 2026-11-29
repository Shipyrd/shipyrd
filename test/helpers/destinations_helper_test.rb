require "test_helper"

class DestinationsHelperTest < ActionView::TestCase
  setup do
    @application = create(:application)
    @application.update_column(:badge_key, "badge-key")
    @destination = create(:destination, application: @application, name: "production")
  end

  test "destination_badge deploy image" do
    assert_equal "https://img.shields.io/endpoint?url=https://badge.test/applications/#{@application.badge_key}/destinations/#{@destination.name}/badge/deploy.json",
      destination_badge(@destination, :deploy)
  end

  test "destination_badge deploy markdown" do
    assert_equal "[![#{@destination.name}](https://img.shields.io/endpoint?url=https://badge.test/applications/#{@application.badge_key}/destinations/#{@destination.name}/badge/deploy.json)](https://shipyrd.test)",
      destination_badge(@destination, :deploy, :markdown)
  end

  test "destination_badge lock image" do
    assert_equal "https://img.shields.io/endpoint?url=https://badge.test/applications/#{@application.badge_key}/destinations/#{@destination.name}/badge/lock.json",
      destination_badge(@destination, :lock)
  end

  test "destination_badge lock markdown" do
    assert_equal "[![#{@destination.name}](https://img.shields.io/endpoint?url=https://badge.test/applications/#{@application.badge_key}/destinations/#{@destination.name}/badge/lock.json)](https://shipyrd.test)",
      destination_badge(@destination, :lock, :markdown)
  end

  test "destination_badge uses default when destination name is nil" do
    @destination.update!(name: nil)

    assert_equal "https://img.shields.io/endpoint?url=https://badge.test/applications/#{@application.badge_key}/destinations/#{@destination.name || "default"}/badge/deploy.json",
      destination_badge(@destination, :deploy)
  end

  test "deploy_run_duration spans the newest and oldest events of a run" do
    finished = Time.current.change(usec: 0)
    events = [
      build(:deploy, application: @application, recorded_at: finished),
      build(:deploy, application: @application, recorded_at: finished - 90.seconds)
    ]

    assert_equal 90, deploy_run_duration(events)
  end

  test "deploy_run_duration is zero for a single event" do
    events = [build(:deploy, application: @application, recorded_at: Time.current)]

    assert_equal 0, deploy_run_duration(events)
  end

  test "deploy_run_duration is unknown when an event has no recorded_at" do
    events = [
      build(:deploy, application: @application, recorded_at: nil),
      build(:deploy, application: @application, recorded_at: 1.minute.ago)
    ]

    assert_nil deploy_run_duration(events)
  end
end
