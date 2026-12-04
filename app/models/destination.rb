class Destination < ApplicationRecord
  class AlreadyLocked < StandardError; end

  belongs_to :application, optional: true, touch: true
  belongs_to :locker, class_name: "User", optional: true, foreign_key: :locked_by_user_id
  has_many :deploys, through: :application
  has_many :servers, dependent: :destroy
  has_many :channels, through: :application

  validates :name, uniqueness: {scope: :application_id}, on: :create # rubocop:disable Rails/UniqueValidationWithoutIndex

  scope :latest, -> { order(created_at: :desc) }

  def self.name_from_api(name)
    name.blank? || name == "default" ? nil : name
  end

  broadcasts

  delegate :name, to: :application, prefix: true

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

  def lock!(user)
    under_row_lock do
      raise AlreadyLocked, "#{display_name} is already locked by #{locked_by || "someone else"}." if locked?

      update!(locked_at: Time.current, locker: user)
    end

    dispatch_notifications(:lock, {locked_at: locked_at, user_id: user.id})
  end

  def unlock!(user)
    unlocked = under_row_lock do
      next false unless locked?

      update!(locked_at: nil, locker: nil)
    end

    dispatch_notifications(:unlock, {user_id: user.id}) if unlocked
  end

  def on_deck_url
    return nil if application.repository_url.blank?
    return nil if latest_deployed_sha.blank? || latest_deployed_sha.include?("uncommitted")
    return nil if branch.blank?

    "#{application.repository_url}/compare/#{latest_deployed_sha}...#{branch}"
  end

  def latest_deploy
    deploys.where(
      destination: name,
      command: %i[deploy setup]
    ).last
  end

  def latest_post_deploy
    deploys.where(
      destination: name,
      command: %i[deploy setup],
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

  def under_row_lock(&)
    self.class.transaction do
      reload(lock: true)
      yield
    end
  end
end
