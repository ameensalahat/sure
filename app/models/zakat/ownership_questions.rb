module Zakat
  # Which shared accounts still need their owner to set the shares before a
  # zakat result can be shown. Only accounts that are still zakatable after
  # the review count, so a house kept for use is never asked about.
  #
  # lines: the user's breakdown (Zakat::Calculator::Row or Zakat::Line).
  class OwnershipQuestions
    attr_reader :user, :family

    def initialize(user:, family:, lines:, valuation: nil, rule_set: nil)
      @user = user
      @family = family
      @lines = lines.map { |item| item.respond_to?(:line) ? item.line : item }
      @valuation = valuation
      @rule_set = rule_set
    end

    # Accounts the user owns whose split is not confirmed and that still
    # have zakatable lines.
    def for_owner
      @for_owner ||= zakatable_accounts
        .select { |account| account.owner_id == user.id && ownership.needs_split?(account) }
    end

    # Accounts shared with the user, owned by someone else, whose owner has
    # not confirmed the split and would be asked to (zakatable for them).
    def waiting_on
      @waiting_on ||= family.accounts.historical
        .where(id: AccountShare.where(user_id: user.id).select(:account_id))
        .where.not(owner_id: user.id)
        .includes(:accountable, :account_shares, :owner)
        .order(:name)
        .select { |account| ownership.needs_split?(account) && zakatable_for_owner?(account) }
    end

    private
      attr_reader :lines

      def ownership
        @ownership ||= Zakat::Ownership.new(user: user, family: family)
      end

      def zakatable_accounts
        lines.select { |line| line.treatment == :zakatable }.map(&:account).uniq
      end

      # The owner's own review answers decide whether the account is
      # zakatable for them.
      def zakatable_for_owner?(account)
        owner_settings = Zakat::Settings.new(account.owner)
        rule_set_for(owner_settings)
          .classify(account, settings: owner_settings, valuation: valuation_for(account))
          .any? { |line| line.treatment == :zakatable }
      end

      def rule_set_for(owner_settings)
        @rule_set || Zakat::Madhhab.for(owner_settings.madhhab)
      end

      def valuation_for(account)
        @valuation ||= Zakat::Valuation.new(as_of: Zakat::Settings.new(user).zakat_date || Date.current)
        @valuation.preload([ account ])
      end
  end
end
