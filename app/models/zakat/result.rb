module Zakat
  # status: :due | :not_due | :disabled | :missing_settings | :missing_prices
  # Money members are in the family currency and already scaled by the
  # user's ownership share. lines: Array<Zakat::Calculator::Row>.
  # ownership: { account_id => percent }. alternative: the same figures
  # under the other nisab basis (Phase 3), or nil.
  Result = Data.define(
    :status, :reason, :madhhab, :lines,
    :gross_assets, :zakatable_total, :add_back, :deductible_total, :net,
    :nisab, :zakat_due, :already_paid, :remaining, :purify_total,
    :start_date, :zakat_date,
    :nisab_detail,  # { basis:, gold_per_gram:, silver_per_gram:, source: }
    :hawl_detail,   # { net_at_start:, nisab_at_start:, net_at_end:, nisab_at_end:, reached_zero_on: }
    :ownership, :pending_questions, :alternative
  ) do
    def initialize(status:, reason: nil, madhhab: nil, lines: [],
                   gross_assets: nil, zakatable_total: nil, add_back: nil, deductible_total: nil, net: nil,
                   nisab: nil, zakat_due: nil, already_paid: nil, remaining: nil, purify_total: nil,
                   start_date: nil, zakat_date: nil, nisab_detail: nil, hawl_detail: nil,
                   ownership: {}, pending_questions: [], alternative: nil)
      super
    end
  end
end
