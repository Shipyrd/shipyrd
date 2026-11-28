class Destination < ApplicationRecord
  # Raised by #lock! when the destination is already locked, by anyone, the
  # would-be locker included. Nothing was changed; #destination is reloaded, so
  # its locker and locked_at say who holds it and since when.
  class AlreadyLocked < StandardError
    attr_reader :destination

    def initialize(destination)
      @destination = destination
      super("#{destination.display_name} is already locked by #{destination.locked_by || "someone"}")
    end
  end

  # Raised by #unlock! when the destination is not locked. Nothing was changed
  # or notified.
  class NotLocked < StandardError
    attr_reader :destination

    def initialize(destination)
      @destination = destination
      super("#{destination.display_name} is not locked")
    end
  end

  belongs_to :application, optional: true, touch: true
  belongs_to :locker, class_name: "User", optional: true, foreign_key: :locked_by_user_id
  has_many :deploys, through: :application
  has_many :servers, dependent: :destroy
  has_many :channels, through: :application

  scope :latest, -> { order(created_at: :desc) }

  broadcasts

  def application_name
    application.name
  end

  def new_servers_available?
    servers.where(last_connected_at: nil).any?
  end

  def dispatch_notifications(event, details)
    channels.each do |channel|
      next unless channel.events.include?(event.to_s)

      channel.notifications.create!(
        event: event,
        destination: self,
        details: details
      )
    end
  end

  def unlocked?
    locked_at.blank?
  end

  def locked?
    locked_at.present?
  end

  def outside_business_hours?
    auto_lock_outside_business_hours? && application&.organization&.outside_business_hours?
  end

  def locked_by
    locker&.display_name
  end

  # Locks the destination for user, or raises AlreadyLocked if it is locked
  # already. The dashboard, the JSON API and Slack all lock through this, and it
  # checks and locks under a row lock, so no two of them can both see the
  # destination free and both lock it. Notifies once the lock is committed.
  def lock!(user)
    under_row_lock do
      raise AlreadyLocked, self if locked?

      update!(locked_at: Time.current, locker: user)
    end

    dispatch_notifications(:lock, {locked_at: locked_at, user_id: user.id})
  end

  # Unlocks the destination, whoever holds the lock, or raises NotLocked if it
  # is not locked. Checks under the same row lock as #lock!, so two unlocks at
  # once notify once. Notifies once the unlock is committed.
  def unlock!(user)
    under_row_lock do
      raise NotLocked, self unless locked?

      update!(locked_at: nil, locker: nil)
    end

    dispatch_notifications(:unlock, {user_id: user.id})
  end

  def on_deck_url
    return nil if application.repository_url.blank?
    return nil if latest_deployed_sha.blank? || latest_deployed_sha =~ /uncommitted/
    return nil if branch.blank?

    "#{application.repository_url}/compare/#{latest_deployed_sha}...#{branch}"
  end

  def latest_deploy
    deploys.where(
      destination: name,
      command: [:deploy, :setup]
    ).last
  end

  def latest_post_deploy
    deploys.where(
      destination: name,
      command: [:deploy, :setup],
      status: "post-deploy"
    ).last
  end

  def latest_deployed_sha
    @latest_deployed_sha ||= latest_post_deploy&.version
  end

  def display_name
    name.presence || "default"
  end

  def default?
    name.blank?
  end

  def production?
    name == "production"
  end

  private

  # The block's value, decided and acted on with this row locked. Not
  # with_lock: that takes its row lock by calling lock!, which this class
  # defines as "lock for deploys". Leave the block with `next`, not `return`,
  # which would leave the transaction too; raising rolls it back.
  def under_row_lock(&block)
    self.class.transaction do
      reload(lock: true)
      block.call
    end
  end
end
