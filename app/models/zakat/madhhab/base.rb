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
      def interest_policy = raise(NotImplementedError) # -> :exclude_and_purify
      def joint_ownership_policy = raise(NotImplementedError) # -> :each_owner_own_share
    end
  end
end
