module Zakat
  module Madhhab
    class Hanafi < Base
      def key = "hanafi"
      def classify(account, settings:, valuation:) = AccountRules.new(settings, valuation: valuation).classify(account)
      def questions(account, settings:, valuation:) = AccountRules.new(settings, valuation: valuation).questions(account)
      def deduct_debts? = true            # zakat-rulings.md: Debt deduction, hanafi
      def allows_early_payment? = true    # zakat-rulings.md: Paying zakat early
      def hawl_checker = Hawl
      # Interest is not owned: it leaves the zakat base and is given away in
      # full (IIFA 10 (10/2)).
      def interest_policy = :exclude_and_purify
      # Each co-owner pays on their own share once it reaches nisab with
      # their other wealth; shares are not pooled.
      def joint_ownership_policy = :each_owner_own_share
    end
  end
end
