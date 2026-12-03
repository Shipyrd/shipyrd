require "test_helper"

class UsersHelperTest < ActionView::TestCase
  test "the Claude Code command shows a placeholder unless given a token" do
    assert_includes mcp_claude_code_command, %(--header "Authorization: Bearer <your API token>")
    assert_includes mcp_claude_code_command("abc"), %(--header "Authorization: Bearer abc")
  end

  test "the JSON configuration is valid JSON with the server URL and header" do
    config = JSON.parse(mcp_json_config("abc"))

    assert_equal({"url" => "https://mcp.shipyrd.io/mcp", "headers" => {"Authorization" => "Bearer abc"}}, config.dig("mcpServers", "shipyrd"))
  end
end
