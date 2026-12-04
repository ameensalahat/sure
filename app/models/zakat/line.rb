module Zakat
  # One row of the zakat breakdown.
  # treatment: :zakatable | :exempt | :deductible | :needs_answer | :purify
  # amount: Money in the account's (or holding's) own currency, 100% of the
  #   item, or nil. The engine converts it and applies the ownership share.
  # security: the Security for a holding-level line, otherwise nil.
  Line = Data.define(:account, :security, :label, :treatment, :amount, :reason, :question_key, :evidence) do
    def initialize(security: nil, **attrs)
      super
    end
  end
end
