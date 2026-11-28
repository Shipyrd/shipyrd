# Who the token belongs to and their organizations, each with whether it has an
# active subscription. Answers for any valid user token: the API is not gated on
# billing. The hosted MCP server is, and it decides that from this response.
class Api::MeController < Api::BaseController
  def show
    @user = current_user
    @organizations = current_user.organizations.order(:name)
  end
end
