# frozen_string_literal: true

class Server < ApplicationRecord
  belongs_to :destination, counter_cache: true

  broadcasts
end
