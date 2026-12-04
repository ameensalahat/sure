module Zakat
  # Interest an account has received and not yet given away. Interest is an
  # inflow (negative entry amount) labelled "Interest" or in a category named
  # like Plaid's interest-earned aliases. Purifications are outflows in the
  # "Interest purification" category on the same account. Amounts are in the
  # account currency; a missing exchange rate raises Money::ConversionError
  # rather than counting as zero.
  class InterestDetector
    LABEL = "Interest".freeze

    attr_reader :account

    def initialize(account)
      @account = account
    end

    def interest_received(as_of:)
      sum(interest_entries(as_of))
    end

    def purified(as_of:)
      category = Zakat::Purifications.category_for(account.family)
      return zero unless category

      sum(account_entries(as_of).where("entries.amount > 0").where(id: transaction_entries.where(transactions: { category_id: category.id })))
    end

    def outstanding_interest(as_of:)
      outstanding = interest_received(as_of: as_of) - purified(as_of: as_of)
      outstanding.negative? ? zero : outstanding
    end

    def self.category_aliases
      PlaidAccount::Transactions::CategoryTaxonomy::CATEGORIES_MAP
        .dig(:income, :detailed_categories, :income_interest_earned, :aliases)
    end

    private
      def interest_entries(as_of)
        labelled_transactions = transaction_entries.where(transactions: { investment_activity_label: LABEL })
        categorized = transaction_entries
          .joins("INNER JOIN categories ON categories.id = transactions.category_id")
          .where("LOWER(categories.name) IN (?)", self.class.category_aliases)
        labelled_trades = Entry
          .joins("INNER JOIN trades ON trades.id = entries.entryable_id AND entries.entryable_type = 'Trade'")
          .where(trades: { investment_activity_label: LABEL })

        account_entries(as_of)
          .where("entries.amount < 0")
          .where(id: labelled_transactions.select(:id))
          .or(account_entries(as_of).where("entries.amount < 0").where(id: categorized.select(:id)))
          .or(account_entries(as_of).where("entries.amount < 0").where(id: labelled_trades.select(:id)))
      end

      def transaction_entries
        Entry.joins("INNER JOIN transactions ON transactions.id = entries.entryable_id AND entries.entryable_type = 'Transaction'")
      end

      def account_entries(as_of)
        account.entries.where(excluded: false).where("entries.date <= ?", as_of)
      end

      def sum(entries)
        entries.to_a.sum(zero) do |entry|
          Money.new(entry.amount.abs, entry.currency).exchange_to(account.currency, date: entry.date)
        end
      end

      def zero
        Money.new(0, account.currency)
      end
  end
end
