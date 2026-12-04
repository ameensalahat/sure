module Zakat
  # What each account held on one date, from the daily balances and holdings
  # rows. It is the only source of amounts for the rules and the engine, so a
  # line and the hawl can never disagree; it never reads an account's current
  # balance.
  #
  # A day without a row carries the account's previous row forward. Rows are
  # read per batch of accounts (one query per table); an account that was not
  # preloaded is read on first use.
  class Valuation
    attr_reader :as_of

    def initialize(as_of:, accounts: [])
      @as_of = as_of
      @balances = {}
      @holdings = {}
      preload(accounts)
    end

    def preload(accounts)
      ids = accounts.map(&:id).uniq - @balances.keys
      return self if ids.empty?

      ids.each do |id|
        @balances[id] = nil
        @holdings[id] = []
      end
      load_balances(ids)
      load_holdings(ids)
      self
    end

    # false when the account has no balances row on or before as_of
    def existed?(account)
      !row_for(account).nil?
    end

    def balance(account)
      Money.new(row_for(account)&.fetch(:balance) || 0, account.currency)
    end

    def cash_balance(account)
      Money.new(row_for(account)&.fetch(:cash_balance) || 0, account.currency)
    end

    # The account's holdings rows on its latest holdings date on or before
    # as_of, without zero quantities.
    def holdings(account)
      preload([ account ])
      @holdings.fetch(account.id)
    end

    private
      def row_for(account)
        preload([ account ])
        @balances.fetch(account.id)
      end

      def load_balances(ids)
        Balance
          .joins(:account)
          .where(account_id: ids)
          .where("balances.currency = accounts.currency")
          .where("balances.date <= ?", as_of)
          .select("DISTINCT ON (balances.account_id) balances.account_id, balances.end_balance, balances.end_cash_balance")
          .order("balances.account_id, balances.date DESC")
          .each do |row|
            @balances[row.account_id] = { balance: row.end_balance, cash_balance: row.end_cash_balance }
          end
      end

      def load_holdings(ids)
        Holding
          .where(account_id: ids)
          .where(
            "holdings.date = (SELECT MAX(latest.date) FROM holdings latest " \
            "WHERE latest.account_id = holdings.account_id AND latest.date <= ?)",
            as_of
          )
          .where.not(qty: 0)
          .includes(:security)
          .order(amount: :desc)
          .each { |holding| @holdings[holding.account_id] << holding }
      end
  end
end
