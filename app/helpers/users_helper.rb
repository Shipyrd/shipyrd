module UsersHelper
  MCP_URL = "https://mcp.shipyrd.io/mcp".freeze
  TOKEN_PLACEHOLDER = "<your API token>".freeze

  def mcp_claude_code_command(token = TOKEN_PLACEHOLDER)
    %(claude mcp add --transport http shipyrd #{MCP_URL} \\\n  --header "Authorization: Bearer #{token}")
  end

  def mcp_json_config(token = TOKEN_PLACEHOLDER)
    JSON.pretty_generate({mcpServers: {shipyrd: {url: MCP_URL, headers: {Authorization: "Bearer #{token}"}}}})
  end
end
