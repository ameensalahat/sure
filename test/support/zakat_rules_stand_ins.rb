# Stand-ins for Zakat::Settings and Zakat::Payments, which the zakat-rules
# branch adds. Include this module in a test to load them; the real classes
# win as soon as they exist. Delete this file once that branch is merged.
module ZakatRulesStandIns
end

unless defined?(Zakat::Settings)
  class Zakat::Settings
    def initialize(user)
      @user = user
    end
  end
end

unless defined?(Zakat::Payments)
  class Zakat::Payments
    def initialize(user:, family:)
      @user = user
      @family = family
    end
  end
end
