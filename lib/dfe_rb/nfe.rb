require "bigdecimal"

require_relative "nfe/states"
require_relative "nfe/signature"
require_relative "nfe/access_key"
require_relative "nfe/endpoints"
require_relative "nfe/status_codes"
require_relative "nfe/retirements"
require_relative "nfe/names"
require_relative "nfe/schema"
require_relative "nfe/schemas"
require_relative "nfe/xml_writer"
require_relative "nfe/apportion"
require_relative "nfe/sugar"
require_relative "nfe/scope"
require_relative "nfe/simples_ibs_cbs"
require_relative "nfe/totals"
require_relative "nfe/rates"
require_relative "nfe/tables"
require_relative "nfe/calculator"
require_relative "nfe/resolver"
require_relative "nfe/reference_rules"
require_relative "nfe/no_ie_rules"
require_relative "nfe/advance_payment_rules"
require_relative "nfe/validator"
require_relative "nfe/invoice"
require_relative "nfe/document"
require_relative "nfe/errors"
require_relative "nfe/responses"
require_relative "nfe/results"
require_relative "nfe/requests"
require_relative "nfe/epec"
require_relative "nfe/events"
require_relative "nfe/registry"
require_relative "nfe/client"

module DfeRb
  # Emission of NF-e (modelo 55, layout 4.00).
  module Nfe
    Formatter = DfeRb::Formatter
  end
end

require_relative "nfe/distribution"
