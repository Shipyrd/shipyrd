require "net/http"
require "json"

class User < ApplicationRecord
  has_many :memberships, dependent: :destroy
  has_many :organizations, through: :memberships, counter_cache: true
  # Every application in every organization the user belongs to. Read-only, as
  # a nested has_many :through is.
  has_many :applications, through: :organizations
  has_many :deploys, foreign_key: :performer, primary_key: :username, inverse_of: "user"
  has_many :email_addresses, dependent: :destroy
  has_many :oauth_tokens, dependent: :destroy

  has_secure_token length: 64
  has_secure_password validations: false
  generates_token_for :email_verification, expires_in: 24.hours do
    email_verified_at&.to_i
  end
  generates_token_for :unsubscribe, expires_in: 2.weeks
  validates :password, length: {minimum: 10, maximum: 72}, if: -> { password.present? }

  validates :username, allow_blank: true, url: {no_local: true}
  validates :email, uniqueness: true, presence: true, format: {with: /\A([^@\s]+)@((?:[-a-z0-9]+\.)+[a-z]{2,})\z/i}

  after_create :store_email_address
  after_create_commit :queue_populate_avatar
  after_create_commit :enqueue_add_to_buttondown

  scope :has_password, -> { where.not(password_digest: nil) }

  attr_accessor :organization_name

  def email_verified?
    email_verified_at.present?
  end

  def verification_grace_period?
    !email_verified? && created_at > 7.days.ago
  end

  def verification_required?
    !email_verified? && !verification_grace_period?
  end

  def display_name
    display_username || name
  end

  def first_letter
    display_name.first
  end

  def display_username
    return github_username if github_user?

    username
  end

  def self.lookup_performer(organization_id, performer)
    user = lookup_user(organization_id, performer)

    return user.display_name if user

    /github\.com/.match?(performer) ? performer.split("/").last : performer
  end

  def self.lookup_user(organization_id, performer)
    if /github\.com/.match?(performer)
      Organization.find(organization_id).users.find_by(username: performer)
    elsif /@/.match?(performer)
      EmailAddress.find_by(email: performer)&.user
    end
  end

  def github_user?
    username =~ /github\.com/
  end

  def github_username
    return unless github_user?

    username.split("/").last
  end

  def queue_populate_avatar
    return false if avatar_url.present? || Rails.env.test? || !github_user?

    AvatarImporterJob.perform_later(id)
  end

  def populate_avatar_url
    url = URI("https://api.github.com/users/#{github_username}")
    response = Net::HTTP.start(url.host, url.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
      http.request(Net::HTTP::Get.new(url.path))
    end
    user_info = JSON.parse(response.body)

    return if user_info["avatar_url"].blank?

    update!(avatar_url: "#{user_info["avatar_url"]}&s=100")
  end

  def enqueue_add_to_buttondown
    return if ENV["COMMUNITY_EDITION"] != "0"
    AddToButtondownJob.perform_later(id, ip_address: Current.request_ip)
  end

  private

  def store_email_address
    email_addresses.find_or_create_by(email: email)
  end
end
