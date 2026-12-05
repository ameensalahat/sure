module Zakat
  module Madhhab
    # Every madhhab rule set implements these. Add new policy methods here only
    # when a second madhhab needs them.
    class Base
      def key = raise(NotImplementedError)
      # valuation: the account values on the zakat date (Zakat::Valuation)
      def classify(account, settings:, valuation:) = raise(NotImplementedError) # -> Array<Zakat::Line>
      def deduct_debts? = raise(NotImplementedError)
      def allows_early_payment? = raise(NotImplementedError)
      def hawl_checker = raise(NotImplementedError) # -> class with .new(accounts:, currency:, zakat_date:, nisab_on:)
      # The questions the user can answer for this account, as
      # [[question_key, security_or_nil], ...]
      def questions(account, settings:, valuation:) = raise(NotImplementedError)
      # The question keys whose answer can change this madhhab's result;
      # the review asks only these. -> Array<Symbol>
      def relevant_question_keys = raise(NotImplementedError)
      def interest_policy = raise(NotImplementedError) # -> :exclude_and_purify
      def joint_ownership_policy = raise(NotImplementedError) # -> :each_owner_own_share
    end
  end
end
