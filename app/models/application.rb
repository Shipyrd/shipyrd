class Application < ApplicationRecord
  has_secure_token length: 64
  has_secure_token :badge_key

  belongs_to :organization, counter_cache: true
  has_many :deploys, dependent: :destroy, inverse_of: "application"
  has_many :oauth_tokens, dependent: :destroy
  has_many :channels, dependent: :destroy
  has_many :webhooks, dependent: :destroy
  has_many :incoming_webhooks, dependent: :destroy
  has_many :destinations, dependent: :destroy do
    def find_or_create_with_hosts(hosts_string:, name:)
      destination = begin
        find_or_create_by!(name: name)
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        find_by!(name: name)
      end

      return if hosts_string.blank?

      hosts = hosts_string.split(",")

      return destination if destination.servers.where(host: hosts).count == hosts.count

      hosts.each do |host|
        destination.servers.find_or_create_by!(host: host)
      end

      destination
    end
  end

  validates :repository_url, url: {allow_blank: true, no_local: true}
  validates :slug,
    presence: true,
    format: {with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, message: "may only contain lowercase letters, numbers, and dashes"},
    uniqueness: {scope: :organization_id, case_sensitive: false}

  before_validation :generate_slug

  broadcasts_refreshes # When an application is created, updated, or destroyed a refresh is streamed to "applications"
  broadcasts # For broadcasting deploys as they come in

  accepts_nested_attributes_for :destinations, allow_destroy: true

  def destination_names
    destinations.group(:name).pluck(:name)
  end

  def display_name
    name.presence || slug
  end

  def current_status(destination:)
    latest_deploy(destination: destination).status
  end

  def latest_deploy(destination:)
    deploys.where(destination: destination, command: %i[deploy setup]).last
  end

  def repository_name
    repository_url.split("/").last
  end

  def repository_username
    repository_url.split("/").slice(-2)
  end

  private

  def generate_slug
    return if slug.present?

    base = (name.presence || key).to_s.parameterize
    return if base.blank?

    candidate = base
    counter = 1
    scope = self.class.where(organization_id: organization_id)
    scope = scope.where.not(id: id) if persisted?

    while scope.exists?(slug: candidate)
      counter += 1
      candidate = "#{base}-#{counter}"
    end

    self.slug = candidate
  end
end
