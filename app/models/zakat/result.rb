module Zakat
  # status: :due | :not_due | :disabled | :missing_settings | :missing_prices
  #   | :needs_ownership (the user must set the shares of ownership_needed)
  #   | :waiting_for_owner (another owner must set the shares of waiting_on).
  #   Both carry the lines but no totals, nisab result, zakat due or remaining.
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
    :ownership, :pending_questions, :alternative,
    :ownership_needed, :waiting_on # Arrays of Account
  ) do
    def initialize(status:, reason: nil, madhhab: nil, lines: [],
                   gross_assets: nil, zakatable_total: nil, add_back: nil, deductible_total: nil, net: nil,
                   nisab: nil, zakat_due: nil, already_paid: nil, remaining: nil, purify_total: nil,
                   start_date: nil, zakat_date: nil, nisab_detail: nil, hawl_detail: nil,
                   ownership: {}, pending_questions: [], alternative: nil, ownership_needed: [], waiting_on: [])
      super
    end
  end
end
