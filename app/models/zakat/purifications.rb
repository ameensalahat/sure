module Zakat
  # Giving away interest is recorded as an ordinary transaction in an
  # "Interest purification" category. It is not zakat. The category is
  # created only when the user records a purification.
  class Purifications
    CATEGORY_NAME = "Interest purification".freeze
    CATEGORY_ICON = "hand-heart".freeze

    attr_reader :user, :family

    def self.category_for(family)
      family.categories.find_by(name: CATEGORY_NAME)
    end

    def initialize(user:, family:)
      @user = user
      @family = family
    end

    def category
      self.class.category_for(family)
    end

    # amount: a positive number in the account's currency. Giving the money
    # away is an outflow, so the entry amount is positive.
    def record!(account:, amount:, date:)
      raise ArgumentError, "Interest can only be purified from an account you own" unless owned_accounts.exists?(account.id)

      amount = BigDecimal(amount.to_s)
      raise ArgumentError, "Purification must be greater than zero" unless amount.positive?

      # Created first and outside any transaction: on a concurrent insert the
      # rescue needs a usable connection.
      purification_category = find_or_create_category!

      entry = account.entries.create!(
        date: date,
        name: CATEGORY_NAME,
        amount: amount,
        currency: account.currency,
        entryable: Transaction.new(category: purification_category)
      )

      entry.sync_account_later
      entry
    end

    private
      def find_or_create_category!
        family.categories.find_or_create_by!(name: CATEGORY_NAME) do |category|
          category.color = Category::COLORS.first
          category.lucide_icon = CATEGORY_ICON
        end
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        family.categories.find_by!(name: CATEGORY_NAME)
      end

      def owned_accounts
        family.accounts.where(owner_id: user.id)
      end
  end
end
