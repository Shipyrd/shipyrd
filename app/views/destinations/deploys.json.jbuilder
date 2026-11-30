json.array! @deploys do |deploy|
  json.extract! deploy, :id, :recorded_at, :status, :performer, :version, :commit_message,
    :service_version, :hosts, :command, :subcommand, :destination, :role, :runtime,
    :created_at, :updated_at
end
