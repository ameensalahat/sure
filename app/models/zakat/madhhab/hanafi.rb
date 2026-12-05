module Zakat
  module Madhhab
    class Hanafi < Base
      def key = "hanafi"
      def classify(account, settings:, valuation:) = AccountRules.new(settings, valuation: valuation).classify(account)
      def questions(account, settings:, valuation:) = AccountRules.new(settings, valuation: valuation).questions(account)
      # Not :metal_intent (gold and silver count whatever the intention) and
      # not :repayment_expected (money owed is paid on when received either
      # way, zakat-rulings.md).
      def relevant_question_keys = %i[other_asset_kind hold_to_sell share_intent]
      def deduct_debts? = true            # zakat-rulings.md: Debt deduction, hanafi
      def allows_early_payment? = true    # zakat-rulings.md: Paying zakat early
      def hawl_checker = Hawl
      # zakat-rulings.md, nisab drops during the year (Hanafi): only the start
      # and the end count; only reaching zero breaks the hawl.
      def hawl_breaks_below_nisab? = false
      # Interest is not owned: it leaves the zakat base and is given away in
      # full (IIFA 10 (10/2)).
      def interest_policy = :exclude_and_purify
      # Each co-owner pays on their own share once it reaches nisab with
      # their other wealth; shares are not pooled.
      def joint_ownership_policy = :each_owner_own_share
      # zakat-rulings.md, Crops: a tenth of land watered by rain, rivers or springs, half a tenth
      # where watering cost the owner (Bukhari 1483). Abu Hanifa sets no nisab and no hawl
      # (Dar al-Ifta Egypt 15610).
      HARVEST_RULE = HarvestRule.new(
        rates: { "natural" => BigDecimal("0.10"), "costly" => BigDecimal("0.05") },
        nisab_kg: nil,
        evidence: "Bukhari 1483; Dar al-Ifta Egypt 15610"
      )
      def harvest_rule = HARVEST_RULE
    end
  end
end
