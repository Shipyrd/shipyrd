json.application do
  json.extract! @application, :id, :name, :slug
  json.display_name @application.display_name
end

json.destination @destination.display_name
json.commit @commit

json.deploys @grouped_deploys do |deploy_group|
  deploy = deploy_group.first

  json.version deploy.version
  json.status deploy.status
  json.state deploy.run_state(current_event_id: @current_event_id)
  json.performer deploy.performer
  json.recorded_at deploy.recorded_at
  json.started_at deploy_group.last.recorded_at
  json.finished_at deploy.recorded_at
  json.duration_seconds deploy_run_duration(deploy_group)
  json.commit_message deploy.commit_message
  json.runtime deploy.runtime
  json.command deploy.command
  json.subcommand deploy.subcommand
  json.role deploy.role
  json.service_version deploy.service_version
  json.compare_url deploy.compare_url

  if @include_events
    json.events deploy_group.reverse do |event|
      json.status event.status
      json.recorded_at event.recorded_at
      json.role event.role
      json.runtime event.runtime
      json.performer event.performer
    end
  end
end
