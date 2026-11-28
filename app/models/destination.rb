class Destination < ApplicationRecord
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

  def lock!(user)
    update!(
      locked_at: Time.current,
      locker: user
    )

    dispatch_notifications(:lock, {locked_at: Time.current, user_id: user.id})
  end

  def unlock!(user)
    update!(
      locked_at: nil,
      locker: nil
    )

    dispatch_notifications(:unlock, {user_id: user.id})
  end

  # Locks for user unless the destination is already locked, by anyone. Returns
  # :locked, or :already_locked with nothing changed; #locker says by whom.
  #
  # The dashboard, the JSON API and Slack all lock through this, and it decides
  # under a row lock, so no two of them can both see the destination free and
  # both lock it. Not with_lock: that takes its row lock by calling lock!, which
  # this class overrides to mean "lock for deploys".
  def lock_unless_locked(user)
    under_row_lock do
      next :already_locked if locked?

      lock!(user)
      :locked
    end
  end

  # Unlocks the destination, whoever holds the lock, unless it is not locked.
  # Returns :unlocked, or :not_locked with nothing changed or notified. Under the
  # same row lock, so two unlocks at once notify once.
  def unlock_if_locked(user)
    under_row_lock do
      next :not_locked unless locked?

      unlock!(user)
      :unlocked
    end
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

  # The block's value, decided and acted on with this row locked. `next`, not
  # `return`, to leave the block: a return would leave the transaction too.
  def under_row_lock(&block)
    self.class.transaction do
      reload(lock: true)
      block.call
    end
  end
end
